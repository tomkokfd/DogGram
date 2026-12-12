#!/usr/bin/env python3
"""CloudGram profile server: stores each user's visual profile and hands out the changes.

PUT /v1/profile          {"id": int, "token": str, "profile": object or null}
GET /v1/profiles?since=N {"rev": int, "items": [{"id": int, "profile": object or null}], "more": bool}

POST /v1/activate        {"code": str, "device": str, "user": int} {"ok": bool, "until": int, "bot": str, "error": str}
POST /v1/license         {"device": str, "user": int}              {"ok": true, "until": int, "blocked": bool, "bot": str}
GET /v1/status?user=N    {"ok": true, "blocked": bool}             asked every few seconds, so a block applies at once

The first publisher of an id binds it to its token.
"""
import hashlib
import hmac
import json
import os
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import cloudgram_db

PORT = int(os.environ.get("CLOUDGRAM_PORT", "8790"))
KEY = os.environ["CLOUDGRAM_KEY"]
DB_PATH = os.environ.get("CLOUDGRAM_DB", "cloudgram.db")
MAX_BODY = 1_500_000
PAGE_BYTES = 3_000_000
MAX_PROFILES = 5000
REQUESTS_PER_MINUTE = 240

lock = threading.Lock()
slots = threading.BoundedSemaphore(8)
hits = {}

def database():
    return cloudgram_db.connect(DB_PATH)


def limited(address):
    now = int(time.time() // 60)
    with lock:
        if len(hits) > 10000:
            hits.clear()
        minute, count = hits.get(address, (now, 0))
        if minute != now:
            minute, count = now, 0
        hits[address] = (minute, count + 1)
        return count >= REQUESTS_PER_MINUTE


class Handler(BaseHTTPRequestHandler):
    timeout = 20

    def log_message(self, format, *args):
        pass

    def reply(self, status, value):
        body = json.dumps(value, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def allowed(self):
        if limited(self.client_address[0]):
            self.reply(429, {"error": "rate"})
            return False
        if not hmac.compare_digest(self.headers.get("X-CloudGram-Key", "").encode(), KEY.encode()):
            self.reply(403, {"error": "key"})
            return False
        return True

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/v1/status":
            if not self.allowed():
                return
            try:
                user = int(parse_qs(url.query).get("user", [""])[0])
                assert 0 < user < 2 ** 63
            except (ValueError, AssertionError):
                return self.reply(400, {"error": "user"})
            return self.reply(200, {"ok": True, "blocked": cloudgram_db.banned(database(), user)})
        if url.path != "/v1/profiles":
            return self.reply(404, {"error": "path"})
        if not self.allowed():
            return
        try:
            since = max(0, int(parse_qs(url.query).get("since", ["0"])[0]))
        except ValueError:
            return self.reply(400, {"error": "since"})
        with slots:
            items, size, revision, more = [], 0, since, False
            db = database()
            with lock:
                latest = db.execute("SELECT COALESCE(MAX(rev), 0) FROM profiles").fetchone()[0]
                if since > latest:
                    # The database was recreated: start over.
                    revision = since = 0
                for user_id, profile, rev in db.execute("SELECT id, profile, rev FROM profiles WHERE rev > ? ORDER BY rev", (since,)):
                    if items and size + len(profile or "") > PAGE_BYTES:
                        more = True
                        break
                    items.append({"id": user_id, "profile": json.loads(profile) if profile else None})
                    size += len(profile or "")
                    revision = rev
            self.reply(200, {"rev": revision, "items": items, "more": more})

    def do_PUT(self):
        if self.path != "/v1/profile":
            return self.reply(404, {"error": "path"})
        if not self.allowed():
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_BODY:
            return self.reply(413, {"error": "size"})
        # Read before taking a slot, so that a slow sender can't hold one.
        body = self.rfile.read(length)
        with slots:
            try:
                data = json.loads(body)
                user_id, token, profile = data["id"], data["token"], data["profile"]
                assert type(user_id) is int and 0 < user_id < 2 ** 63
                assert isinstance(token, str) and 16 <= len(token) <= 200
                assert profile is None or isinstance(profile, dict)
            except Exception:
                return self.reply(400, {"error": "body"})
            digest = hashlib.sha256(token.encode()).hexdigest()
            encoded = None if profile is None else json.dumps(profile, separators=(",", ":"))
            db = database()
            with lock:
                if cloudgram_db.banned(db, cloudgram_db.profile_user(user_id)):
                    return self.reply(403, {"error": "blocked"})
                row = db.execute("SELECT token FROM profiles WHERE id = ?", (user_id,)).fetchone()
                if row and not hmac.compare_digest(row[0], digest):
                    return self.reply(409, {"error": "owner"})
                if not row and db.execute("SELECT COUNT(*) FROM profiles").fetchone()[0] >= MAX_PROFILES:
                    return self.reply(507, {"error": "full"})
                revision = db.execute("SELECT COALESCE(MAX(rev), 0) FROM profiles").fetchone()[0] + 1
                db.execute("INSERT OR REPLACE INTO profiles (id, token, profile, rev) VALUES (?, ?, ?, ?)", (user_id, digest, encoded, revision))
            self.reply(200, {"ok": True})

    def do_POST(self):
        if self.path not in ("/v1/activate", "/v1/license"):
            return self.reply(404, {"error": "path"})
        if not self.allowed():
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0 or length > 2000:
            return self.reply(413, {"error": "size"})
        body = self.rfile.read(length)
        with slots:
            try:
                data = json.loads(body)
                device, user = data["device"], data["user"]
                assert isinstance(device, str) and 16 <= len(device) <= 200
                assert type(user) is int and 0 < user < 2 ** 63
                code = data.get("code", "")
                assert isinstance(code, str) and len(code) <= 40
            except Exception:
                return self.reply(400, {"error": "body"})
            digest = hashlib.sha256(device.encode()).hexdigest()
            db = database()
            bot = cloudgram_db.setting(db, "bot_username")
            blocked = cloudgram_db.banned(db, user)
            if self.path == "/v1/license":
                cloudgram_db.connected(db, digest, user)
                until = 0 if blocked else cloudgram_db.device_until(db, digest)
                return self.reply(200, {"ok": True, "until": until, "blocked": blocked, "bot": bot})
            if blocked:
                return self.reply(200, {"ok": False, "error": "blocked", "blocked": True, "bot": bot})
            until, error = cloudgram_db.activate(db, code.strip().upper(), digest, user)
            if error:
                return self.reply(200, {"ok": False, "error": error, "bot": bot})
            self.reply(200, {"ok": True, "until": until, "bot": bot})


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
