#!/bin/sh
# Asks for the bot's tokens (they are not shown while typing), saves them and starts the bot.
set -eu
ENV_FILE=/etc/cloudgram-bot.env

ask() {
    printf '%s: ' "$1" >&2
    stty -echo
    read -r value || value=""
    stty echo
    printf '\n' >&2
    printf '%s' "$value" | tr -d '[:space:]'
}

trap 'stty echo' EXIT INT TERM
BOT_TOKEN=$(ask "Токен бота от @BotFather")
[ -n "$BOT_TOKEN" ] || { echo "Без токена бот не запустится."; exit 1; }
CRYPTOPAY_TOKEN=$(ask "Токен Crypto Pay из @CryptoBot (Enter — пропустить)")
XROCKET_KEY=$(ask "Ключ Rocket Pay из @xRocket (Enter — пропустить)")

umask 077
printf 'BOT_TOKEN=%s\nCRYPTOPAY_TOKEN=%s\nXROCKET_KEY=%s\n' "$BOT_TOKEN" "$CRYPTOPAY_TOKEN" "$XROCKET_KEY" > "$ENV_FILE"
systemctl enable cloudgram-bot >/dev/null 2>&1
systemctl restart cloudgram-bot
sleep 5
journalctl -u cloudgram-bot -n 5 --no-pager -o cat
systemctl is-active cloudgram-bot
