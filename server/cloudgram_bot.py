#!/usr/bin/env python3
"""The CloudGram bot: trial codes, payments (Stars, CryptoBot, xRocket, ENOT), the IPA and the admin panel."""
import html
import json
import os
import re
import sys
import threading
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request
import uuid

import cloudgram_db

TOKEN = os.environ.get("BOT_TOKEN", "")
XROCKET_URL = os.environ.get("XROCKET_URL", "https://pay.api.xrocket.exchange").rstrip("/")
ENOT_URL = os.environ.get("ENOT_URL", "https://api.enot.io").rstrip("/")
DB_PATH = os.environ.get("CLOUDGRAM_DB", "cloudgram.db")
ADMIN = int(os.environ.get("CLOUDGRAM_ADMIN", "5533679637"))
SUPPORT = os.environ.get("CLOUDGRAM_SUPPORT", "keepsere")
BANNER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "banner.jpg")

# Where the app is downloaded from; a link or a file sent by the admin replaces it.
IPA_URL = "https://t.me/clouddgram/2"
PLANS = {"month": (30, "30 дней"), "forever": (cloudgram_db.FOREVER_DAYS, "Навсегда")}
DEFAULT_PRICES = {"month": ("250", "4", "350"), "forever": ("650", "10", "900")}
# Payment keys, entered in the admin panel: (environment variable as a fallback, what the admin is asked for).
KEYS = {
    "xrocket_key": ("XROCKET_KEY", "API-ключ xRocket Pay (xRocket → xRocket Pay → приложение)"),
    "enot_shop": ("ENOT_SHOP_ID", "shop_id кассы ENOT (кабинет ENOT → Кассы → Интеграция)"),
    "enot_secret": ("ENOT_SECRET", "секретный ключ кассы ENOT"),
    "cryptopay_token": ("CRYPTOPAY_TOKEN", "токен Crypto Pay из @CryptoBot"),
}
PROVIDERS = {"cryptobot": ("cryptopay_token",), "xrocket": ("xrocket_key",), "enot": ("enot_shop", "enot_secret")}
KINDS = {"trial": "Пробная неделя", "month": "30 дней", "forever": "Навсегда"}

# Premium emoji of the t.me/addemoji/tgiosicons pack, with what is shown without them.
EMOJI = {
    "gift": ("6032644646587338669", "🎁"), "star": ("6034923938486684992", "⭐"), "plane": ("6028346797368283073", "✈️"),
    "apple": ("5775870512127283512", "🍏"), "gear": ("6032742198179532882", "⚙️"), "back": ("5960671702059848143", "⬅️"),
    "refresh": ("6030657343744644592", "🔁"), "edit": ("6039779802741739617", "✏️"), "cross": ("5774077015388852135", "❌"),
    "check": ("5774022692642492953", "✅"), "info": ("6028435952299413210", "ℹ️"), "question": ("6030848053177486888", "❓"),
    "lock": ("6037249452824072506", "🔒"), "download": ("6039802767931871481", "⬇️"), "send": ("6039391666547201160", "⬆️"),
    "shield": ("6030445631921721471", "🛡"), "megaphone": ("6021418126061605425", "📢"), "bell": ("6039486778597970865", "🔔"),
    "chat": ("6030784887093464891", "💬"), "bulb": ("5891120964468480450", "💡"), "user": ("6035084557378654059", "👤"),
    "users": ("6032609071373226027", "👥"), "party": ("6041731551845159060", "🎉"), "wave": ("6041921818896372382", "👋"),
    "bolt": ("5884428842780594914", "⚡"), "money": ("5778421276024509124", "💰"), "diamond": ("6037083366438737901", "💎"),
    "shop": ("5920332557466997677", "🏪"), "new": ("5895669571058142797", "🆕"), "crown": ("5805553606635559688", "👑"),
    "sparkle": ("5940660740758184142", "✨"), "link": ("6028171274939797252", "🔗"), "code": ("5940433880585605708", "🔨"),
    "copy": ("6034969813032374911", "📄"), "trash": ("6039522349517115015", "🗑"), "folder": ("6037475557082403885", "📁"),
}


def e(name):
    emoji_id, fallback = EMOJI[name]
    return f'<tg-emoji emoji-id="{emoji_id}">{fallback}</tg-emoji>'


def button(text, emoji=None, data=None, url=None, copy=None, style=None):
    result = {"text": text, "emoji": emoji}
    if data is not None:
        result["callback_data"] = data
    elif url is not None:
        result["url"] = url
    else:
        result["copy_text"] = {"text": copy}
    if style:
        result["style"] = style
    return result


def markup(rows, premium):
    keyboard = []
    for row in rows:
        out = []
        for item in row:
            item = dict(item)
            name = item.pop("emoji", None)
            if name:
                if premium:
                    item["icon_custom_emoji_id"] = EMOJI[name][0]
                else:
                    item["text"] = f"{EMOJI[name][1]} {item['text']}"
            out.append(item)
        keyboard.append(out)
    return {"inline_keyboard": keyboard}


# MARK: Bot API

class ApiError(Exception):
    def __init__(self, code, description):
        super().__init__(f"{code}: {description}")
        self.code = code
        self.description = description


def multipart(fields, files):
    boundary = uuid.uuid4().hex
    body = b""
    for key, value in fields.items():
        if not isinstance(value, str):
            value = json.dumps(value)
        body += f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"\r\n\r\n{value}\r\n'.encode()
    for key, (filename, data) in files.items():
        body += f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"; filename="{filename}"\r\nContent-Type: application/octet-stream\r\n\r\n'.encode()
        body += data + b"\r\n"
    body += f"--{boundary}--\r\n".encode()
    return body, f"multipart/form-data; boundary={boundary}"


def api(method, params, files=None, timeout=35):
    if files:
        body, content_type = multipart(params, files)
    else:
        body, content_type = json.dumps(params).encode(), "application/json"
    request = urllib.request.Request(f"https://api.telegram.org/bot{TOKEN}/{method}", data=body, headers={"Content-Type": content_type})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return json.load(response)["result"]
    except urllib.error.HTTPError as error:
        try:
            description = json.load(error).get("description", "")
        except Exception:
            description = ""
        raise ApiError(error.code, description) from None


def call(method, rows=None, files=None, **params):
    """Sends with premium emoji; if Telegram refuses them (the bot's owner has no Premium), with ordinary ones."""
    for premium in (True, False):
        request = dict(params)
        if not premium:
            for key in ("text", "caption"):
                if key in request:
                    request[key] = re.sub(r"<tg-emoji[^>]*>(.*?)</tg-emoji>", r"\1", request[key])
        if rows is not None:
            request["reply_markup"] = markup(rows, premium)
        try:
            return api(method, request, files)
        except ApiError as error:
            if not premium or error.code != 400 or "not modified" in error.description:
                raise


def quietly(method, **params):
    try:
        return call(method, **params)
    except (ApiError, OSError) as error:
        print(f"{method}: {error}", file=sys.stderr, flush=True)
        return None


def db():
    return cloudgram_db.connect(DB_PATH)


def banner(chat_id, caption, rows):
    cached = cloudgram_db.setting(db(), "banner_file_id")
    if cached:
        try:
            return call("sendPhoto", rows=rows, chat_id=chat_id, photo=cached, caption=caption, parse_mode="HTML")
        except ApiError as error:
            if error.code != 400:
                raise
    with open(BANNER, "rb") as source:
        data = source.read()
    result = call("sendPhoto", rows=rows, files={"photo": ("banner.jpg", data)}, chat_id=str(chat_id), caption=caption, parse_mode="HTML")
    cloudgram_db.set_setting(db(), "banner_file_id", result["photo"][-1]["file_id"])
    return result


def show(chat_id, screen, message=None):
    """Turns the pressed message into the screen, or sends it as a new one."""
    caption, rows = screen
    if message and message.get("photo"):
        try:
            return call("editMessageCaption", rows=rows, chat_id=chat_id, message_id=message["message_id"], caption=caption, parse_mode="HTML")
        except ApiError as error:
            if "not modified" in error.description:
                return None
    return banner(chat_id, caption, rows)


# MARK: Screens

def price(plan):
    stars, usd, _ = DEFAULT_PRICES[plan]
    return (int(cloudgram_db.setting(db(), f"price_{plan}_stars", stars)), cloudgram_db.setting(db(), f"price_{plan}_usd", usd))


def rubles(plan):
    return cloudgram_db.setting(db(), f"price_{plan}_rub", DEFAULT_PRICES[plan][2])


def secret(name):
    return cloudgram_db.setting(db(), name) or os.environ.get(KEYS[name][0], "")


def enabled(provider):
    return provider in PROVIDERS and all(secret(name) for name in PROVIDERS[provider])


def money(provider, plan):
    """(amount, how it is shown)."""
    if provider == "enot":
        return rubles(plan), f"{rubles(plan)} ₽"
    usd = price(plan)[1]
    return usd, f"{usd}$"


def date(timestamp):
    return time.strftime("%d.%m.%Y", time.gmtime(timestamp + 3 * 3600))


BACK = [button("Назад", "back", data="home")]


def home(user):
    name = html.escape(user.get("first_name", ""))
    caption = (
        f"{e('wave')} <b>{name}, добро пожаловать в CloudGram!</b>\n\n"
        "Telegram для iPhone, в котором профиль выглядит так, как хочешь ты:\n\n"
        f"<blockquote>{e('gift')} любые NFT-подарки и свой конструктор\n"
        f"{e('crown')} значки, галочки, Premium и эмодзи-статус\n"
        f"{e('diamond')} номер +888, юзернеймы и карточка GRAM\n"
        f"{e('user')} чужой профиль вместо своего\n"
        f"{e('users')} всё это видят другие пользователи CloudGram</blockquote>\n\n"
        f"{e('sparkle')} <b>Первая неделя бесплатно.</b>"
    )
    rows = [
        [button("Пробная неделя", "gift", data="trial", style="success")],
        [button("Купить доступ", "diamond", data="buy", style="primary")],
        [button("Мои коды", "code", data="codes"), button("Как установить", "apple", data="install")],
        [button("Инфо", "info", data="info"), button("Поддержка", "chat", url=f"https://t.me/{SUPPORT}")],
    ]
    if user["id"] == ADMIN:
        rows.append([button("Админка", "gear", data="admin")])
    return caption, rows


def code_screen(code, title):
    caption = (
        f"{e('party')} <b>{title}</b>\n\n"
        f"Ваш код активации:\n<code>{code}</code>\n\n"
        "<b>Как включить:</b>\n"
        "<blockquote>1. Откройте CloudGram.\n"
        "2. Трижды нажмите на вкладку «Чаты».\n"
        "3. «Ввести код активации» и вставьте код.</blockquote>\n\n"
        f"{e('lock')} Код работает на одном устройстве."
    )
    rows = [
        [button("Скопировать код", "copy", copy=code, style="success")],
        [button("Как установить", "apple", data="install")],
        BACK,
    ]
    return caption, rows


def buy():
    month_stars, month_usd = price("month")
    forever_stars, forever_usd = price("forever")
    caption = (
        f"{e('diamond')} <b>Доступ к CloudGram</b>\n\n"
        f"<blockquote>{e('bolt')} <b>30 дней</b> — {month_stars} {e('star')}, {month_usd}$ или {rubles('month')} ₽\n"
        f"{e('crown')} <b>Навсегда</b> — {forever_stars} {e('star')}, {forever_usd}$ или {rubles('forever')} ₽</blockquote>\n\n"
        "После оплаты бот сразу пришлёт код активации."
    )
    rows = [
        [button("30 дней", "bolt", data="plan:month", style="primary")],
        [button("Навсегда", "crown", data="plan:forever", style="success")],
        BACK,
    ]
    return caption, rows


def methods(plan):
    stars, usd = price(plan)
    caption = f"{e('money')} <b>{PLANS[plan][1]}</b>\n\nВыберите способ оплаты:"
    rows = [[button(f"Звёздами Telegram · {stars}", "star", data=f"pay:stars:{plan}", style="primary")]]
    if enabled("enot"):
        rows.append([button(f"Карта · СБП · крипта · {rubles(plan)} ₽", "diamond", data=f"pay:enot:{plan}", style="success")])
    if enabled("cryptobot"):
        rows.append([button(f"CryptoBot · {usd}$", "money", data=f"pay:cryptobot:{plan}")])
    if enabled("xrocket"):
        rows.append([button(f"xRocket · {usd} USDT", "plane", data=f"pay:xrocket:{plan}")])
    rows.append([button("Назад", "back", data="buy")])
    return caption, rows


def code_state(row):
    kind, activated, until, revoked = row
    if revoked:
        return "отозван"
    if not activated:
        return "не активирован"
    if until >= 2_100_000_000:
        return "активен навсегда"
    return f"активен до {date(until)}" if until > time.time() else "закончился"


def my_codes(user_id):
    found = db().execute("SELECT code, kind, activated, until, revoked FROM codes WHERE owner = ? ORDER BY created DESC LIMIT 6", (user_id,)).fetchall()
    if not found:
        return f"{e('folder')} <b>Мои коды</b>\n\nПока пусто. Возьмите пробную неделю!", [[button("Пробная неделя", "gift", data="trial", style="success")], BACK]
    lines = [f"<code>{code}</code>\n{KINDS.get(kind, kind)} · {code_state((kind, activated, until, revoked))}" for code, kind, activated, until, revoked in found]
    rows = [[button(f"Скопировать {code[:4]}…", "copy", copy=code)] for code, *_ in found[:3]]
    return f"{e('folder')} <b>Мои коды</b>\n\n" + "\n\n".join(lines), rows + [BACK]


def ipa_url():
    return cloudgram_db.setting(db(), "ipa_url", IPA_URL)


def install():
    caption = (
        f"{e('apple')} <b>Как установить</b>\n\n"
        "<blockquote>1. Скачайте IPA-файл кнопкой ниже.\n"
        "2. На компьютере установите Sideloadly и iTunes.\n"
        "3. Подключите iPhone, перетащите IPA в Sideloadly.\n"
        "4. Введите свой Apple ID и нажмите Start.\n"
        "5. iPhone: Настройки → Основные → VPN и управление устройством → доверять.\n"
        "6. Включите «Режим разработчика» в разделе «Конфиденциальность».</blockquote>\n\n"
        f"{e('bulb')} С бесплатным Apple ID приложение нужно переподписывать раз в 7 дней."
    )
    rows = [
        [button("Скачать IPA", "download", url=ipa_url(), style="success") if ipa_url() else button("Скачать IPA", "download", data="ipa", style="success")],
        [button("Sideloadly", "link", url="https://sideloadly.io")],
        BACK,
    ]
    return caption, rows


def info():
    caption = (
        f"{e('info')} <b>О CloudGram</b>\n\n"
        "Это Telegram для iPhone с визуальным оформлением.\n\n"
        f"<blockquote>{e('shield')} Значки, подарки, номера и балансы — <b>визуальные</b>. Это не настоящие NFT, не настоящие деньги и не настоящий Premium.\n"
        f"{e('users')} Их видите вы и другие пользователи CloudGram. Остальные видят ваш обычный профиль.\n"
        f"{e('lock')} Не используйте их, чтобы выдавать за настоящее.</blockquote>\n\n"
        f"Поддержка: @{SUPPORT}"
    )
    return caption, [[button("Условия", "shield", data="terms")], BACK]


TERMS = (
    "<b>Условия CloudGram</b>\n\n"
    "1. Вы покупаете доступ к приложению на выбранный срок. Один код — одно устройство.\n"
    "2. Всё оформление визуальное и не даёт прав на настоящие подарки, юзернеймы, номера, звёзды или монеты.\n"
    "3. Запрещено использовать оформление для обмана других людей.\n"
    "4. Возврат возможен, если код не активирован: напишите в поддержку.\n"
    f"5. Поддержка: @{SUPPORT}. Поддержка Telegram по этим покупкам не помогает."
)


def admin_home():
    database = db()
    users = database.execute("SELECT COUNT(*) FROM users").fetchone()[0]
    trials = database.execute("SELECT COUNT(*) FROM codes WHERE kind = 'trial'").fetchone()[0]
    active = database.execute("SELECT COUNT(*) FROM codes WHERE revoked = 0 AND until > ?", (int(time.time()),)).fetchone()[0]
    paid = database.execute("SELECT COUNT(*) FROM codes WHERE payment IS NOT NULL").fetchone()[0]
    stars = database.execute("SELECT COALESCE(SUM(CAST(amount AS INTEGER)), 0) FROM invoices WHERE provider = 'stars' AND status = 'paid'").fetchone()[0]
    channel = cloudgram_db.setting(database, "channel") or "выключена"
    if ipa_url():
        ipa = html.escape(ipa_url())
    else:
        ipa = "загружен файлом" if cloudgram_db.setting(database, "ipa_file_id") else "нет — пришлите файл .ipa или ссылку t.me в этот чат"
    caption = (
        f"{e('gear')} <b>Админка</b>\n\n"
        f"<blockquote>{e('users')} Пользователей: {users}\n{e('gift')} Пробных кодов: {trials}\n"
        f"{e('check')} Активных подписок: {active}\n{e('money')} Оплат: {paid} · {stars} {e('star')}\n"
        f"{e('megaphone')} Обязательная подписка: {html.escape(channel)}\n{e('download')} IPA: {ipa}</blockquote>\n\n"
        "Возврат звёзд: <code>/refund ID_пользователя ID_платежа</code>"
    )
    rows = [
        [button("Выдать код", "gift", data="adm:give", style="success"), button("Отозвать код", "trash", data="adm:revoke", style="danger")],
        [button("Оплата", "diamond", data="adm:pay", style="primary")],
        [button("Цены", "money", data="adm:prices"), button("Канал", "megaphone", data="adm:channel")],
        [button("Рассылка", "send", data="adm:broadcast"), button("Блокировки", "lock", data="adm:bans", style="danger")],
        [button("Обновить", "refresh", data="admin")],
        BACK,
    ]
    return caption, rows


ADMIN_BACK = [button("Назад", "back", data="admin")]

# What the admin's next message means.
pending = {}


def bans_screen():
    users = [row[0] for row in db().execute("SELECT user FROM bans ORDER BY created DESC LIMIT 20").fetchall()]
    listing = "\n".join(f"{person(user)} · <code>{user}</code>" for user in users) or "Никто не заблокирован."
    caption = (f"{e('lock')} <b>Блокировки в CloudGram</b>\n\n<blockquote>{listing}</blockquote>\n\n"
               "Заблокированный увидит в приложении «Ваш аккаунт заблокирован!», а функции CloudGram отключатся в течение минуты.")
    rows = [[button("Заблокировать", "lock", data="adm:ban", style="danger")]]
    rows += [[button(f"Разблокировать {user}", "check", data=f"adm:unban:{user}", style="success")] for user in users]
    return caption, rows + [ADMIN_BACK]


def confirm_ban(user_id):
    if user_id == ADMIN:
        return "Себя заблокировать нельзя.", [ADMIN_BACK]
    caption = f"{e('lock')} Заблокировать {person(user_id)} (<code>{user_id}</code>) в CloudGram?"
    return caption, [[button("Да, заблокировать", "lock", data=f"adm:banok:{user_id}", style="danger")], ADMIN_BACK]


def find_user(text):
    """A Telegram id, or a @username of somebody the bot or the app has seen."""
    if text.isdigit() and 0 < int(text) < 2 ** 52:
        return int(text)
    name = text.lstrip("@").lower()
    if not name:
        return None
    known = db().execute("SELECT user FROM devices UNION SELECT id FROM users LIMIT 500").fetchall()
    for (user_id,) in known:
        try:
            if api("getChat", {"chat_id": user_id}).get("username", "").lower() == name:
                return user_id
        except (ApiError, OSError):
            pass
    return None


def payments_screen(note=""):
    def state(provider):
        if enabled(provider):
            return f"{e('check')} подключено"
        missing = [name for name in PROVIDERS[provider] if not secret(name)]
        if len(missing) < len(PROVIDERS[provider]):
            return f"{e('cross')} не хватает: {', '.join(missing)}"
        return f"{e('cross')} выключено"

    caption = (
        f"{e('diamond')} <b>Оплата</b>\n\n"
        f"<blockquote>Звёзды Telegram: {e('check')} всегда включены\n"
        f"ENOT (карта, СБП, крипта): {state('enot')}\n"
        f"xRocket: {state('xrocket')}\n"
        f"CryptoBot: {state('cryptobot')}</blockquote>\n\n"
        "Нажмите на ключ и пришлите его сообщением. Бот сохранит ключ и удалит сообщение."
    )
    if note:
        caption += f"\n\n{note}"
    rows = [
        [button("ENOT: shop_id", "edit", data="adm:key:enot_shop"), button("ENOT: ключ", "lock", data="adm:key:enot_secret")],
        [button("xRocket: ключ", "lock", data="adm:key:xrocket_key"), button("CryptoBot: токен", "lock", data="adm:key:cryptopay_token")],
        [button("Проверить ключи", "refresh", data="adm:paytest", style="success")],
        ADMIN_BACK,
    ]
    return caption, rows


def test_provider(provider):
    """Asks the payment system something harmless to see whether it accepts the keys."""
    try:
        if provider == "cryptobot":
            http_json("https://pay.crypt.bot/api/getMe", {"Crypto-Pay-API-Token": secret("cryptopay_token")})
        elif provider == "xrocket":
            http_json(XROCKET_URL + "/api/v1/app-info", {"Authorization": "Bearer " + secret("xrocket_key")})
        else:
            query = urllib.parse.urlencode({"shop_id": secret("enot_shop"), "invoice_id": str(uuid.uuid4())})
            try:
                http_json(f"{ENOT_URL}/invoice/info?{query}", {"x-api-key": secret("enot_secret")})
            except urllib.error.HTTPError as error:
                # "No such invoice" means the shop and the key were accepted.
                if error.code != 404:
                    raise
    except urllib.error.HTTPError as error:
        return f"{e('cross')} ошибка {error.code}, проверьте ключи"
    except (OSError, ValueError):
        return f"{e('cross')} не отвечает"
    return f"{e('check')} ключи приняты"


def test_payments():
    titles = {"enot": "ENOT", "xrocket": "xRocket", "cryptobot": "CryptoBot"}
    lines = [f"{titles[name]}: {test_provider(name)}" for name in titles if enabled(name)]
    return "\n".join(lines) or "Проверять нечего: ключи ещё не заданы."


def admin_action(action, argument):
    if action == "pay":
        return payments_screen()
    if action == "paytest":
        return payments_screen(test_payments())
    if action == "key" and argument in KEYS:
        pending[ADMIN] = (action, argument)
        return f"{e('lock')} Пришлите {KEYS[argument][1]}.\nЧтобы убрать, пришлите <code>off</code>.", [[button("Назад", "back", data="adm:pay")]]
    if action == "bans":
        return bans_screen()
    if action == "ban" and argument and argument.isdigit():
        return confirm_ban(int(argument))
    if action in ("banok", "unban") and argument and argument.isdigit():
        user_id = int(argument)
        if user_id != ADMIN:
            (cloudgram_db.ban if action == "banok" else cloudgram_db.unban)(db(), user_id)
        return bans_screen()
    if action == "give":
        if argument:
            code = cloudgram_db.new_code(db(), argument, 7 if argument == "trial" else PLANS[argument][0], ADMIN)
            return code_screen(code, f"Код: {KINDS[argument]}")
        rows = [[button(title, "gift", data=f"adm:give:{kind}")] for kind, title in KINDS.items()]
        return f"{e('gift')} Какой код выдать?", rows + [ADMIN_BACK]
    if action == "prices":
        month_stars, month_usd = price("month")
        forever_stars, forever_usd = price("forever")
        caption = (f"{e('money')} <b>Цены</b>\n\n30 дней: {month_stars} {e('star')} / {month_usd}$ / {rubles('month')} ₽\n"
                   f"Навсегда: {forever_stars} {e('star')} / {forever_usd}$ / {rubles('forever')} ₽")
        return caption, [[button("30 дней", "edit", data="adm:price:month"), button("Навсегда", "edit", data="adm:price:forever")], ADMIN_BACK]
    pending[ADMIN] = (action, argument)
    prompts = {
        "price": f"{e('edit')} Пришлите новые цены: звёзды, доллары и рубли через пробел, например <code>250 4 350</code>.",
        "channel": f"{e('megaphone')} Пришлите @юзернейм канала или <code>off</code>. Бот должен быть администратором канала.",
        "broadcast": f"{e('send')} Пришлите сообщение, которое получат все пользователи.",
        "revoke": f"{e('trash')} Пришлите код, который нужно отозвать.",
        "ban": f"{e('lock')} Пришлите ID или @юзернейм того, кого заблокировать.",
    }
    return prompts[action], [ADMIN_BACK]


def broadcast(message_id):
    sent = failed = 0
    for (user_id,) in db().execute("SELECT id FROM users WHERE blocked = 0").fetchall():
        try:
            api("copyMessage", {"chat_id": user_id, "from_chat_id": ADMIN, "message_id": message_id})
            sent += 1
        except ApiError as error:
            failed += 1
            if error.code == 403:
                db().execute("UPDATE users SET blocked = 1 WHERE id = ?", (user_id,))
        except OSError:
            failed += 1
        time.sleep(0.06)
    quietly("sendMessage", chat_id=ADMIN, text=f"Рассылка закончена. Доставлено: {sent}, не доставлено: {failed}.")


def admin_input(message):
    action, argument = pending.pop(ADMIN)
    text = message.get("text", "").strip()
    if action == "key":
        # The key shouldn't stay in the chat.
        quietly("deleteMessage", chat_id=ADMIN, message_id=message["message_id"])
        if text.lower() == "off":
            cloudgram_db.set_setting(db(), argument, "")
            note = "Ключ убран."
        elif re.fullmatch(r"[A-Za-z0-9_.:-]{8,600}", text):
            cloudgram_db.set_setting(db(), argument, text)
            provider = next(name for name, needed in PROVIDERS.items() if argument in needed)
            note = f"Сохранено. {test_provider(provider) if enabled(provider) else 'Теперь задайте остальные ключи.'}"
        else:
            note = "Это не похоже на ключ, ничего не сохранил."
        show(ADMIN, payments_screen(note))
        return
    if action == "broadcast":
        threading.Thread(target=broadcast, args=(message["message_id"],), daemon=True).start()
        answer = "Рассылка пошла."
    elif action == "price":
        match = re.fullmatch(r"(\d{1,6})\s+(\d{1,5}(?:[.,]\d{1,2})?)(?:\s+(\d{1,7}))?", text)
        if match and int(match[1]) > 0:
            cloudgram_db.set_setting(db(), f"price_{argument}_stars", match[1])
            cloudgram_db.set_setting(db(), f"price_{argument}_usd", match[2].replace(",", "."))
            if match[3]:
                cloudgram_db.set_setting(db(), f"price_{argument}_rub", match[3])
            answer = "Цены обновлены."
        else:
            answer = "Не понял. Пример: 250 4 350"
    elif action == "channel":
        if text.lower() == "off":
            cloudgram_db.set_setting(db(), "channel", "")
            answer = "Обязательная подписка выключена."
        elif re.fullmatch(r"@[A-Za-z][A-Za-z0-9_]{3,31}", text):
            cloudgram_db.set_setting(db(), "channel", text)
            answer = f"Теперь нужна подписка на {text}."
        else:
            answer = "Нужен юзернейм вида @channel или off."
    elif action == "ban":
        user_id = find_user(text)
        if user_id:
            show(ADMIN, confirm_ban(user_id))
        else:
            quietly("sendMessage", chat_id=ADMIN, text="Не нашёл такого. Пришлите числовой ID.")
            show(ADMIN, bans_screen())
        return
    else:
        changed = db().execute("UPDATE codes SET revoked = 1 WHERE code = ?", (text.upper(),)).rowcount
        answer = "Код отозван." if changed else "Такого кода нет."
    quietly("sendMessage", chat_id=ADMIN, text=answer)
    show(ADMIN, admin_home())


# MARK: Notifications for the admin

def person(user_id):
    """A clickable name. Telegram only tells a bot the name of somebody who has written to it."""
    database = db()
    row = database.execute("SELECT name FROM users WHERE id = ?", (user_id,)).fetchone()
    name, username = row[0] if row else "", ""
    try:
        chat = api("getChat", {"chat_id": user_id})
        name = " ".join(filter(None, [chat.get("first_name"), chat.get("last_name")])) or name
        username = chat.get("username", "")
    except (ApiError, OSError):
        pass
    link = f'<a href="tg://user?id={user_id}">{html.escape(name or "Открыть профиль")}</a>'
    return f"{link} (@{html.escape(username)})" if username else link


def subscription(device, user_id):
    if user_id == ADMIN:
        return f"{e('crown')} администратор"
    until = cloudgram_db.device_until(db(), device)
    if until >= 2_100_000_000:
        return f"{e('crown')} навсегда"
    if until > time.time():
        return f"{e('check')} активна до {date(until)}"
    return f"{e('lock')} нет подписки"


def event_text(kind, device, user_id, code, created):
    database = db()
    accounts = database.execute("SELECT COUNT(DISTINCT user) FROM devices").fetchone()[0]
    phones = database.execute("SELECT COUNT(DISTINCT device) FROM devices").fetchone()[0]
    moment = time.strftime("%d.%m.%Y, %H:%M", time.gmtime(created + 3 * 3600))
    lines = [f"{e('user')} {person(user_id)}", f"{e('info')} ID: <code>{user_id}</code>"]
    if kind == "activate":
        title = f"{e('party')} <b>Активирован код CloudGram</b>"
        row = database.execute("SELECT kind, owner FROM codes WHERE code = ?", (code,)).fetchone()
        if row:
            lines.append(f"{e('gift')} {KINDS.get(row[0], row[0])}: <code>{code}</code>")
            if row[1] not in (user_id, ADMIN):
                lines.append(f"{e('users')} Код получал: {person(row[1])}")
    else:
        title = f"{e('apple')} <b>CloudGram подключён на iPhone</b>"
    lines.append(f"{e('diamond')} Подписка: {subscription(device, user_id)}")
    lines.append(f"{e('lock')} Устройство: <code>{device[:8].upper()}</code>")
    lines.append(f"{e('bell')} {moment} МСК")
    return (f"{title}\n\n<blockquote>" + "\n".join(lines) + "</blockquote>\n\n"
            f"{e('users')} Всего аккаунтов: {accounts} · устройств: {phones}")


def send_events():
    database = db()
    for event_id, kind, device, user_id, code, created in database.execute(
            "SELECT id, kind, device, user, code, created FROM events WHERE sent = 0 ORDER BY id LIMIT 5").fetchall():
        rows = [[button("Админка", "gear", data="admin")]]
        if user_id != ADMIN:
            rows.insert(0, [button("Заблокировать", "lock", data=f"adm:ban:{user_id}", style="danger")])
        try:
            call("sendMessage", rows=rows, chat_id=ADMIN, text=event_text(kind, device, user_id, code, created),
                 parse_mode="HTML", link_preview_options={"is_disabled": True})
        except ApiError as error:
            # Not sent yet if the admin hasn't pressed Start; a refused message would be retried forever.
            if error.code in (401, 403, 429) or "chat not found" in error.description:
                return
            print(f"event {event_id}: {error}", file=sys.stderr, flush=True)
        database.execute("UPDATE events SET sent = 1 WHERE id = ?", (event_id,))


def poll_events():
    while True:
        time.sleep(3)
        try:
            send_events()
        except Exception:
            traceback.print_exc()


# MARK: Payments

def fulfil(user_id, plan, payment, provider_text):
    database = db()
    if database.execute("SELECT 1 FROM codes WHERE payment = ?", (payment,)).fetchone():
        return
    code = cloudgram_db.new_code(database, plan, PLANS[plan][0], user_id, payment)
    show(user_id, code_screen(code, "Оплата прошла!"))
    quietly("sendMessage", chat_id=ADMIN, parse_mode="HTML",
            text=f"{e('money')} Оплата: {PLANS[plan][1]}, {provider_text}, пользователь <code>{user_id}</code>\n<code>{html.escape(payment)}</code>")


def http_json(url, headers, body=None):
    headers = dict(headers, **{"Content-Type": "application/json", "User-Agent": "CloudGramBot/1.0"})
    request = urllib.request.Request(url, data=None if body is None else json.dumps(body).encode(), headers=headers)
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)


def create_invoice(provider, user_id, plan):
    """Returns (external id, payment link)."""
    amount = money(provider, plan)[0]
    description = f"CloudGram: {PLANS[plan][1]}"
    order = f"{user_id}-{plan}-{uuid.uuid4().hex[:12]}"
    if provider == "cryptobot":
        result = http_json("https://pay.crypt.bot/api/createInvoice", {"Crypto-Pay-API-Token": secret("cryptopay_token")},
                           {"currency_type": "fiat", "fiat": "USD", "amount": amount, "description": description,
                            "payload": f"{user_id}:{plan}", "expires_in": 3600})["result"]
        return str(result["invoice_id"]), result["bot_invoice_url"]
    if provider == "xrocket":
        result = http_json(XROCKET_URL + "/api/v1/invoices", {"Authorization": "Bearer " + secret("xrocket_key")},
                           {"priceCurrency": "USDT", "priceAmount": str(amount), "numPayments": 1, "description": description,
                            "clientInvoiceId": order, "expiresIn": 3600 * 1000})
        return str(result["id"]), result["links"]["telegramBotLink"]
    body = {"amount": float(amount), "order_id": order, "currency": "RUB", "shop_id": secret("enot_shop"),
            "expire": 60, "comment": description}
    bot_name = cloudgram_db.setting(db(), "bot_username")
    if bot_name:
        body["success_url"] = f"https://t.me/{bot_name}"
    result = http_json(ENOT_URL + "/invoice/create", {"x-api-key": secret("enot_secret")}, body)["data"]
    return str(result["id"]), result["url"]


def is_paid(provider, external):
    if provider == "cryptobot":
        result = http_json(f"https://pay.crypt.bot/api/getInvoices?invoice_ids={external}", {"Crypto-Pay-API-Token": secret("cryptopay_token")})["result"]
        return any(str(item["invoice_id"]) == external and item["status"] == "paid" for item in result["items"])
    if provider == "xrocket":
        query = urllib.parse.urlencode({"invoiceId": external})
        result = http_json(f"{XROCKET_URL}/api/v1/invoice?{query}", {"Authorization": "Bearer " + secret("xrocket_key")})
        return result["status"] == "paid"
    query = urllib.parse.urlencode({"shop_id": secret("enot_shop"), "invoice_id": external})
    result = http_json(f"{ENOT_URL}/invoice/info?{query}", {"x-api-key": secret("enot_secret")})["data"]
    return result["invoice_id"] == external and result["status"] == "success"


def check_invoice(invoice_id):
    """True once the invoice is paid; the code is issued exactly once."""
    database = db()
    row = database.execute("SELECT provider, external, user, plan, amount, status FROM invoices WHERE id = ?", (invoice_id,)).fetchone()
    if not row:
        return False
    provider, external, user_id, plan, amount, status = row
    if status == "paid":
        return True
    if not is_paid(provider, external):
        return False
    if database.execute("UPDATE invoices SET status = 'paid' WHERE id = ? AND status != 'paid'", (invoice_id,)).rowcount:
        fulfil(user_id, plan, f"{provider}:{external}", f"{amount}{' ₽' if provider == 'enot' else '$'} через {provider}")
    return True


def poll_invoices():
    while True:
        time.sleep(15)
        try:
            for invoice_id, created in db().execute("SELECT id, created FROM invoices WHERE status = 'active' AND provider != 'stars'").fetchall():
                try:
                    if not check_invoice(invoice_id) and time.time() - created > 2 * 3600:
                        db().execute("UPDATE invoices SET status = 'expired' WHERE id = ?", (invoice_id,))
                except (OSError, KeyError, ValueError) as error:
                    print(f"invoice {invoice_id}: {error}", file=sys.stderr, flush=True)
        except Exception:
            traceback.print_exc()


def pay(chat_id, message, provider, plan):
    if provider == "stars":
        stars = price(plan)[0]
        call("sendInvoice", chat_id=chat_id, title=f"CloudGram: {PLANS[plan][1]}",
             description="Код активации придёт сразу после оплаты.", payload=f"plan:{plan}",
             provider_token="", currency="XTR", prices=[{"label": PLANS[plan][1], "amount": stars}])
        return
    database = db()
    amount, shown = money(provider, plan)
    try:
        external, link = create_invoice(provider, chat_id, plan)
    except (OSError, KeyError, ValueError) as error:
        print(f"{provider}: {error}", file=sys.stderr, flush=True)
        show(chat_id, (f"{e('cross')} Платёжная система сейчас не отвечает. Попробуйте позже или оплатите звёздами.", [[button("Назад", "back", data=f"plan:{plan}")]]), message)
        return
    invoice_id = database.execute("INSERT INTO invoices (provider, external, user, plan, amount, created) VALUES (?, ?, ?, ?, ?, ?)",
                                  (provider, external, chat_id, plan, amount, int(time.time()))).lastrowid
    show(chat_id, (
        f"{e('money')} <b>Счёт на {shown}</b> — {PLANS[plan][1]}\n\nОплатите по кнопке. Код придёт сам, обычно за несколько секунд.",
        [[button("Оплатить", "money", url=link, style="success")],
         [button("Проверить оплату", "refresh", data=f"check:{invoice_id}")],
         [button("Назад", "back", data=f"plan:{plan}")]],
    ), message)


# MARK: Updates

def missing_channel(user_id):
    channel = cloudgram_db.setting(db(), "channel")
    if not channel or user_id == ADMIN:
        return None
    try:
        member = api("getChatMember", {"chat_id": channel, "user_id": user_id})
    except ApiError as error:
        # The bot isn't an admin there: don't lock everybody out.
        print(f"channel check: {error}", file=sys.stderr, flush=True)
        return None
    if member["status"] in ("creator", "administrator", "member") or member.get("is_member"):
        return None
    return channel


def subscribe_screen(channel, then):
    return (
        f"{e('megaphone')} <b>Подпишитесь на наш канал</b>\n\nЭто нужно, чтобы получить доступ.",
        [[button("Открыть канал", "megaphone", url=f"https://t.me/{channel[1:]}", style="primary")],
         [button("Я подписался", "check", data=then, style="success")], BACK],
    )


def remember(user):
    name = " ".join(filter(None, [user.get("first_name"), user.get("last_name")]))
    db().execute("INSERT INTO users (id, name, joined) VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET name = excluded.name, blocked = 0",
                 (user["id"], name, int(time.time())))


def blocked_screen():
    return (f"{e('lock')} <b>Ваш аккаунт заблокирован в CloudGram.</b>",
            [[button("Подать апелляцию", "chat", url=f"https://t.me/{SUPPORT}")]])


def on_callback(query):
    user = query["from"]
    data = query.get("data", "")
    message = query.get("message")
    chat_id = user["id"]
    remember(user)
    quietly("answerCallbackQuery", callback_query_id=query["id"])
    parts = data.split(":")

    if data == "admin" or parts[0] == "adm":
        if user["id"] != ADMIN:
            return
        pending.pop(ADMIN, None)
        show(chat_id, admin_home() if data == "admin" else admin_action(parts[1], parts[2] if len(parts) > 2 else None), message)
        return

    if parts[0] in ("trial", "buy", "plan", "pay"):
        if cloudgram_db.banned(db(), user["id"]):
            show(chat_id, blocked_screen(), message)
            return
        channel = missing_channel(user["id"])
        if channel:
            show(chat_id, subscribe_screen(channel, data), message)
            return

    if data == "home":
        show(chat_id, home(user), message)
    elif data == "trial":
        row = db().execute("SELECT code FROM codes WHERE owner = ? AND kind = 'trial'", (user["id"],)).fetchone()
        # The admin's own trial codes are for handing out.
        code = row[0] if row and user["id"] != ADMIN else cloudgram_db.new_code(db(), "trial", 7, user["id"])
        show(chat_id, code_screen(code, "Пробная неделя ваша!" if not row else "Ваш пробный код"), message)
    elif data == "buy":
        show(chat_id, buy(), message)
    elif parts[0] == "plan" and len(parts) == 2 and parts[1] in PLANS:
        show(chat_id, methods(parts[1]), message)
    elif parts[0] == "pay" and len(parts) == 3 and parts[2] in PLANS:
        if parts[1] == "stars" or enabled(parts[1]):
            pay(chat_id, message, parts[1], parts[2])
    elif parts[0] == "check" and len(parts) == 2 and parts[1].isdigit():
        owner = db().execute("SELECT user FROM invoices WHERE id = ?", (int(parts[1]),)).fetchone()
        if owner and owner[0] == user["id"]:
            try:
                paid = check_invoice(int(parts[1]))
            except (OSError, KeyError, ValueError):
                paid = False
            if not paid:
                quietly("sendMessage", chat_id=chat_id, text="Оплата пока не видна. Если вы уже оплатили, подождите минуту.")
    elif data == "codes":
        show(chat_id, my_codes(user["id"]), message)
    elif data == "install":
        show(chat_id, install(), message)
    elif data == "info":
        show(chat_id, info(), message)
    elif data == "terms":
        show(chat_id, (TERMS, [[button("Назад", "back", data="info")]]), message)
    elif data == "ipa":
        file_id = cloudgram_db.setting(db(), "ipa_file_id")
        if ipa_url():
            quietly("sendMessage", chat_id=chat_id, text=f"Скачать CloudGram: {ipa_url()}")
        elif file_id:
            call("sendDocument", chat_id=chat_id, document=file_id, caption=f"{e('apple')} CloudGram для iPhone", parse_mode="HTML")
        else:
            quietly("sendMessage", chat_id=chat_id, text=f"Файл скоро появится. Напишите @{SUPPORT}, и вам его пришлют.")


def on_message(message):
    user = message.get("from")
    if not user or message["chat"]["type"] != "private":
        return
    chat_id = user["id"]
    remember(user)

    payment = message.get("successful_payment")
    if payment:
        plan = payment["invoice_payload"].partition(":")[2]
        if plan in PLANS:
            charge = payment["telegram_payment_charge_id"]
            db().execute("INSERT INTO invoices (provider, external, user, plan, amount, created, status) VALUES ('stars', ?, ?, ?, ?, ?, 'paid')",
                         (charge, chat_id, plan, str(payment["total_amount"]), int(time.time())))
            fulfil(chat_id, plan, f"stars:{charge}", f"{payment['total_amount']} звёзд")
        return

    document = message.get("document")
    if chat_id == ADMIN and document and document.get("file_name", "").lower().endswith(".ipa"):
        cloudgram_db.set_setting(db(), "ipa_file_id", document["file_id"])
        cloudgram_db.set_setting(db(), "ipa_url", "")
        quietly("sendMessage", chat_id=ADMIN, text="IPA сохранён. Теперь он выдаётся по кнопке «Скачать IPA».")
        return

    text = message.get("text", "")
    command = text.split()[0].split("@")[0] if text.startswith("/") else ""
    if command:
        pending.pop(chat_id, None)
    if chat_id == ADMIN and ADMIN in pending:
        admin_input(message)
    elif chat_id == ADMIN and re.fullmatch(r"https://t\.me/[A-Za-z0-9_+/]+", text):
        cloudgram_db.set_setting(db(), "ipa_url", text)
        quietly("sendMessage", chat_id=ADMIN, text="Ссылка на IPA сохранена.")
    elif command == "/admin" and chat_id == ADMIN:
        show(chat_id, admin_home())
    elif command == "/refund" and chat_id == ADMIN:
        parts = text.split()
        if len(parts) != 3 or not parts[1].isdigit():
            quietly("sendMessage", chat_id=ADMIN, text="/refund ID_пользователя ID_платежа")
            return
        charge = parts[2].removeprefix("stars:")
        try:
            api("refundStarPayment", {"user_id": int(parts[1]), "telegram_payment_charge_id": charge})
        except ApiError as error:
            quietly("sendMessage", chat_id=ADMIN, text=f"Не получилось: {error.description}")
            return
        db().execute("UPDATE codes SET revoked = 1 WHERE payment = ?", (f"stars:{charge}",))
        quietly("sendMessage", chat_id=ADMIN, text="Звёзды возвращены, код отозван.")
    elif command == "/paysupport":
        quietly("sendMessage", chat_id=chat_id, text=f"По вопросам оплаты и возврата напишите @{SUPPORT}.")
    elif command == "/terms":
        show(chat_id, (TERMS, [BACK]))
    elif command == "/buy":
        show(chat_id, blocked_screen() if cloudgram_db.banned(db(), chat_id) else buy())
    else:
        show(chat_id, home(user))


def handle(update):
    if "pre_checkout_query" in update:
        query = update["pre_checkout_query"]
        plan = query["invoice_payload"].partition(":")[2]
        ok = plan in PLANS and query["currency"] == "XTR" and query["total_amount"] == price(plan)[0]
        extra = {} if ok else {"error_message": "Цена изменилась. Откройте оплату заново."}
        quietly("answerPreCheckoutQuery", pre_checkout_query_id=query["id"], ok=ok, **extra)
    elif "callback_query" in update:
        on_callback(update["callback_query"])
    elif "message" in update:
        on_message(update["message"])


def main():
    if not TOKEN:
        sys.exit("BOT_TOKEN is not set")
    me = api("getMe", {})
    cloudgram_db.set_setting(db(), "bot_username", me["username"])
    print(f"Бот @{me['username']} запущен", flush=True)
    quietly("setMyCommands", commands=[
        {"command": "start", "description": "Главное меню"},
        {"command": "buy", "description": "Купить доступ"},
        {"command": "terms", "description": "Условия"},
        {"command": "paysupport", "description": "Помощь с оплатой"},
    ])
    quietly("setMyDescription", description="CloudGram — Telegram для iPhone с твоим оформлением. Первая неделя бесплатно.")
    threading.Thread(target=poll_invoices, daemon=True).start()
    threading.Thread(target=poll_events, daemon=True).start()
    offset = 0
    while True:
        try:
            updates = api("getUpdates", {"offset": offset, "timeout": 50, "allowed_updates": ["message", "callback_query", "pre_checkout_query"]}, timeout=65)
        except (ApiError, OSError, ValueError) as error:
            print(f"getUpdates: {error}", file=sys.stderr, flush=True)
            time.sleep(5)
            continue
        for update in updates:
            offset = update["update_id"] + 1
            try:
                handle(update)
            except Exception:
                traceback.print_exc()


if __name__ == "__main__":
    main()
