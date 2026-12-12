#!/usr/bin/env bash
# Cachy Remote — desinstalador do lado do PC.
# Remove os serviços e (opcionalmente) a configuração local.

set -Eeuo pipefail

CONFIG_DIR="$HOME/.config/cachyremote"
DATA_DIR="$HOME/.local/share/cachyremote"
STATE_DIR="$HOME/.local/state/cachyremote"
UNIT_DIR="$HOME/.config/systemd/user"

say()  { printf '%s\n' "$*"; }
fail() { printf '✗ %s\n' "$*" >&2; }

if [[ $EUID -eq 0 ]]; then
    fail "Rode como seu usuário normal."
    exit 1
fi

say "Parando e desativando serviços…"
systemctl --user disable --now \
    cachyremote-websockify.service \
    cachyremote-vnc.service \
    cachyremote-agent.service 2>/dev/null || true

rm -f \
    "$UNIT_DIR/cachyremote-vnc.service" \
    "$UNIT_DIR/cachyremote-websockify.service" \
    "$UNIT_DIR/cachyremote-agent.service"

systemctl --user daemon-reload
say "Serviços removidos."

read -r -p "Apagar também senha, token e o venv ($CONFIG_DIR, $DATA_DIR)? [s/N] " answer
if [[ "${answer,,}" == "s" || "${answer,,}" == "y" ]]; then
    rm -rf "$CONFIG_DIR" "$DATA_DIR" "$STATE_DIR"
    say "Configuração e dados locais apagados."
else
    say "Configuração mantida (token e senha continuam em $CONFIG_DIR)."
fi

say "Pronto. O TigerVNC e o websockify podem ser removidos com pacman/venv se quiser."
