# CloudGram

CloudGram is an unofficial Telegram iOS client built on the Telegram-iOS source in this repository. On top of
Telegram it adds a visual sandbox: profile decorations, gifts and balances that exist only in CloudGram.

## What the sandbox does

Triple-tap the Settings tab to open the CloudGram panel. Once a value is saved there, the account is in the
sandbox:

- Premium star, check mark, Major / Hold badge, NFT usernames, display number, rating level, address, working
  hours, profile colours and emoji status are drawn over the real profile. Telegram's own data is not changed.
- Gifts (generic and collectible) are sent, bought, upgraded, transferred and deleted for free. Nothing is
  charged and nothing reaches Telegram.
- Stars and GRAM balances show the panel's numbers.
- "Clear" in the panel brings the real profile back.

Other CloudGram users see the profile (not the Stars balance or sent gift messages). Users of the official app
see the real Telegram profile.

## Code

- `submodules/TelegramCore/Sources/CloudGram/` — models, store, gift operations and profile sync.
- `submodules/Postbox/Sources/PostboxDisplayOverlay.swift` — read-time overlay; the database keeps what
  Telegram sent.
- `submodules/TelegramUI/Sources/CloudGramControlController.swift` — the panel.
- `server/cloudgram_server.py` — the profile server (Python standard library only).

The `DogGram.*` UserDefaults keys and the `org.doggram.ios` bundle id are kept from earlier builds, so an
update keeps the login and settings.

## Build

The manual GitHub Actions workflow `.github/workflows/doggram-ipa.yml` ("CloudGram IPA") builds a fake-signed
IPA. It needs the repository secrets `DOGGRAM_API_ID` and `DOGGRAM_API_HASH`. Re-sign the IPA with Sideloadly
or a similar tool before installing. Push notifications don't work without Apple signing entitlements.

## Source

Upstream Telegram-iOS: https://github.com/TelegramMessenger/Telegram-iOS
