# CloudGram

CloudGram is an unofficial Telegram iOS client built on the Telegram-iOS source in this repository. On top of
Telegram it adds a visual sandbox: profile decorations, gifts and balances that exist only in CloudGram.

## What the sandbox does

Triple-tap the Chats tab to open the CloudGram panel. It needs a subscription: a code from the CloudGram bot
(the admin account needs none). Once a value is saved there, the account is in the sandbox:

- Premium star, check mark, Major / Hold badge, NFT usernames, display number, rating level, address, working
  hours, profile colours and emoji status are drawn over the real profile. Telegram's own data is not changed.
- Gifts (generic, sold out and locked ones included, and collectibles) are sent, bought, upgraded, transferred
  and deleted inside CloudGram. They are paid from the panel balances; nothing reaches Telegram. A collectible
  can also be assembled from a collection's model, backdrop and symbol.
- Another user's profile can be shown in place of the own one (on this device only).
- Stars and GRAM balances show the panel's numbers.
- "Clear" in the panel brings the real profile back.
- The GRAM balance screen has visual Top Up and Withdraw; their history exists only on the device.
- In the market a collectible on sale opens its listings; a plain gift is sent from the panel.
- The admin can block an account in the bot: the app shows a "blocked" screen, CloudGram features turn off and
  the published profile is removed. The Telegram account is not affected.

Other CloudGram users see the profile (not the Stars balance or sent gift messages). Users of the official app
see the real Telegram profile.

- «Вывести» opens Telegram's own wallet send screen on the CloudGram GRAM balance; nothing is signed or sent.
- The market gifts Premium (3, 6, 12 months) for Stars from the CloudGram balance, as a local chat message.
- The app asks the server about a block every 4 seconds, so the block screen appears without a relaunch.
- The sandbox never requests Telegram's payment forms for gifts or Premium.

- The panel's «Карточка GRAM» is Telegram's card editor (hold a gift, drop it on the card, turn and resize it); the layout is saved locally and shown to other CloudGram users.

- Crafting uses Telegram's own screen on CloudGram collectibles of one kind: each gift adds 25 %, the used gifts are gone either way, success gives a crafted model.

## Code

- `submodules/TelegramCore/Sources/CloudGram/` — models, store, gift operations and profile sync.
- `submodules/Postbox/Sources/PostboxDisplayOverlay.swift` — read-time overlay; the database keeps what
  Telegram sent.
- `submodules/TelegramUI/Sources/CloudGramControlController.swift` — the panel.
- `server/` — Python standard library only, one shared SQLite database (`cloudgram_db.py`):
  `cloudgram_server.py` (profiles and activation), `cloudgram_bot.py` (the bot: trials, Stars / CryptoBot /
  xRocket / ENOT (card, SBP, crypto) payments, admin panel).

## Server

Both services run as the `cloudgram` user from `/opt/cloudgram` (`cloudgram.service`, `cloudgram-bot.service`).
Payment keys (ENOT shop id and secret, xRocket, CryptoBot) are entered in the bot: Админка → Оплата. They are kept
in the database, whose directory only the service user can read.
The bot's tokens are entered on the server with `sh /opt/cloudgram/setup-bot.sh`; they are stored in
`/etc/cloudgram-bot.env` and are not part of the repository. The license check is made by the app, so it
stops casual sharing of the IPA, not a patched binary.

The `DogGram.*` UserDefaults keys and the `org.doggram.ios` bundle id are kept from earlier builds, so an
update keeps the login and settings.

## Build

The manual GitHub Actions workflow `.github/workflows/doggram-ipa.yml` ("CloudGram IPA") builds a fake-signed
IPA. It needs the repository secrets `DOGGRAM_API_ID` and `DOGGRAM_API_HASH`. Re-sign the IPA with Sideloadly
or a similar tool before installing. Push notifications don't work without Apple signing entitlements.

## Source

Upstream Telegram-iOS: https://github.com/TelegramMessenger/Telegram-iOS
