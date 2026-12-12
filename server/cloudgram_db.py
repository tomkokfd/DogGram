"""The database shared by the CloudGram server and bot."""
import secrets
import sqlite3
import threading
import time

FOREVER_DAYS = 36500
MAX_TIME = 2 ** 31 - 1
# No 0/O and 1/I, so that a code can be typed by hand.
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

SCHEMA = """
CREATE TABLE IF NOT EXISTS profiles (id INTEGER PRIMARY KEY, token TEXT NOT NULL, profile TEXT, rev INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS profiles_rev ON profiles (rev);
CREATE TABLE IF NOT EXISTS codes (
    code TEXT PRIMARY KEY, kind TEXT NOT NULL, days INTEGER NOT NULL, owner INTEGER NOT NULL, created INTEGER NOT NULL,
    device TEXT, user INTEGER, activated INTEGER, until INTEGER, revoked INTEGER NOT NULL DEFAULT 0, payment TEXT
);
CREATE INDEX IF NOT EXISTS codes_device ON codes (device);
CREATE INDEX IF NOT EXISTS codes_owner ON codes (owner);
CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY, name TEXT, joined INTEGER NOT NULL, blocked INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS invoices (
    id INTEGER PRIMARY KEY AUTOINCREMENT, provider TEXT NOT NULL, external TEXT NOT NULL, user INTEGER NOT NULL,
    plan TEXT NOT NULL, amount TEXT NOT NULL, created INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'active'
);
CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS devices (device TEXT NOT NULL, user INTEGER NOT NULL, first INTEGER NOT NULL, PRIMARY KEY (device, user));
CREATE TABLE IF NOT EXISTS bans (user INTEGER PRIMARY KEY, created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, device TEXT NOT NULL, user INTEGER NOT NULL,
    code TEXT, created INTEGER NOT NULL, sent INTEGER NOT NULL DEFAULT 0
);
"""

_local = threading.local()


def connect(path):
    """One connection per thread."""
    connection = getattr(_local, "connection", None)
    if connection is None:
        connection = sqlite3.connect(path, timeout=15, isolation_level=None)
        connection.execute("PRAGMA journal_mode=WAL")
        connection.executescript(SCHEMA)
        _local.connection = connection
    return connection


def setting(db, key, default=""):
    row = db.execute("SELECT value FROM settings WHERE key = ?", (key,)).fetchone()
    return row[0] if row else default


def set_setting(db, key, value):
    db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)", (key, str(value)))


# The bot tells the admin about these. Capped, so that made-up requests can't flood the chat.
MAX_PENDING_EVENTS = 30


def add_event(db, kind, device, user, code=None):
    if db.execute("SELECT COUNT(*) FROM events WHERE sent = 0").fetchone()[0] < MAX_PENDING_EVENTS:
        db.execute("INSERT INTO events (kind, device, user, code, created) VALUES (?, ?, ?, ?, ?)",
                   (kind, device, user, code, int(time.time())))


def connected(db, device, user):
    """Remembers an account that runs CloudGram on a device. The first time, the admin hears of it."""
    if db.execute("INSERT OR IGNORE INTO devices (device, user, first) VALUES (?, ?, ?)", (device, user, int(time.time()))).rowcount:
        add_event(db, "connect", device, user)


def profile_id(user):
    """The id the app publishes a profile under: Telegram's packed form of a user id."""
    return (user & 0xffffffff) | ((user >> 32) << 35)


def profile_user(value):
    return (value & 0xffffffff) | ((value >> 35) << 32)


def banned(db, user):
    return db.execute("SELECT 1 FROM bans WHERE user = ?", (user,)).fetchone() is not None


def ban(db, user):
    db.execute("INSERT OR IGNORE INTO bans (user, created) VALUES (?, ?)", (user, int(time.time())))
    # Others stop seeing the profile.
    db.execute("UPDATE profiles SET profile = NULL, rev = (SELECT COALESCE(MAX(rev), 0) + 1 FROM profiles) WHERE id = ?", (profile_id(user),))


def unban(db, user):
    db.execute("DELETE FROM bans WHERE user = ?", (user,))


def new_code(db, kind, days, owner, payment=None):
    code = "-".join("".join(secrets.choice(ALPHABET) for _ in range(4)) for _ in range(3))
    db.execute("INSERT INTO codes (code, kind, days, owner, created, payment) VALUES (?, ?, ?, ?, ?, ?)",
               (code, kind, days, owner, int(time.time()), payment))
    return code


def device_until(db, device):
    return db.execute("SELECT COALESCE(MAX(until), 0) FROM codes WHERE device = ? AND revoked = 0", (device,)).fetchone()[0]


def activate(db, code, device, user):
    """Binds a code to the device. Returns (until, None) or (None, error)."""
    now = int(time.time())
    db.execute("BEGIN IMMEDIATE")
    try:
        row = db.execute("SELECT kind, days, device, until, revoked FROM codes WHERE code = ?", (code,)).fetchone()
        if not row or row[4]:
            return None, "invalid"
        kind, days, bound, until, _ = row
        if bound and bound != device:
            return None, "used"
        if not bound:
            if kind == "trial" and db.execute("SELECT 1 FROM codes WHERE device = ? AND kind = 'trial'", (device,)).fetchone():
                return None, "trial"
            # A second code prolongs what the device already has.
            until = min(MAX_TIME, max(now, device_until(db, device)) + days * 86400)
            db.execute("UPDATE codes SET device = ?, user = ?, activated = ?, until = ? WHERE code = ?",
                       (device, user, now, until, code))
            add_event(db, "activate", device, user, code)
        elif until <= now:
            return None, "expired"
        return device_until(db, device), None
    finally:
        db.execute("COMMIT")
