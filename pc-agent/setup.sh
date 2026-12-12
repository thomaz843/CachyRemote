#!/usr/bin/env bash
# Cachy Remote — instalador do lado do PC (CachyOS / Arch, KDE Plasma 6 Wayland).
#
# O que faz:
#   1. instala TigerVNC (se faltar) e cria a senha VNC
#   2. instala websockify num venv local
#   3. instala o agente de atalhos em ~/.local/share/cachyremote
#   4. cria e ativa três serviços de usuário do systemd
#   5. imprime IP, portas e token para colar no app
#
# Rode como o seu usuário normal (não como root).

set -Eeuo pipefail

GREEN=$'\033[1;32m'
YELLOW=$'\033[1;33m'
RED=$'\033[1;31m'
DIM=$'\033[2m'
RESET=$'\033[0m'

say()  { printf '%s\n' "$*"; }
ok()   { printf '%s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
fail() { printf '%s✗%s %s\n' "$RED" "$RESET" "$*" >&2; }
dim()  { printf '%s%s%s\n' "$DIM" "$*" "$RESET"; }

ASSUME_YES=0
RESET_VNC=0
NEW_TOKEN=0
for arg in "$@"; do
    case "$arg" in
        -y|--yes) ASSUME_YES=1 ;;
        --reset-vnc) RESET_VNC=1 ;;
        --new-token) NEW_TOKEN=1 ;;
        -h|--help)
            cat <<'EOF'
Uso: ./setup.sh [opções]

  -y, --yes        não pergunta nada (instala pacotes e aceita padrões)
  --reset-vnc      redefine a senha VNC
  --new-token      gera um token novo para o agente
EOF
            exit 0
            ;;
        *) fail "Opção desconhecida: $arg"; exit 1 ;;
    esac
done

if [[ $EUID -eq 0 ]]; then
    fail "Rode como seu usuário normal. O script usa sudo quando precisa."
    exit 1
fi

if ! command -v pacman >/dev/null 2>&1; then
    fail "Este installer é para Arch/CachyOS (pacman não encontrado)."
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.config/cachyremote"
DATA_DIR="$HOME/.local/share/cachyremote"
STATE_DIR="$HOME/.local/state/cachyremote"
UNIT_DIR="$HOME/.config/systemd/user"
AGENT_JSON="$CONFIG_DIR/agent.json"
VNC_PASSWD="$CONFIG_DIR/vncpasswd"
TOKEN=""

say ""
say "${GREEN}Cachy Remote${RESET} — configuração do PC"
dim "config: $CONFIG_DIR"
say ""

# ---------------------------------------------------------------------------
# 1. Dependências
# ---------------------------------------------------------------------------

need_pkgs=()
command -v w0vncserver >/dev/null 2>&1 || need_pkgs+=(tigervnc)
command -v gio >/dev/null 2>&1 || need_pkgs+=(glib2)
command -v notify-send >/dev/null 2>&1 || need_pkgs+=(libnotify)
command -v playerctl >/dev/null 2>&1 || need_pkgs+=(playerctl)
command -v wpctl >/dev/null 2>&1 || need_pkgs+=(wireplumber)
command -v curl >/dev/null 2>&1 || need_pkgs+=(curl)

DESKTOP="${XDG_CURRENT_DESKTOP:-}"
COMPOSITOR="desconhecido"
if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" || "${DESKTOP,,}" == *hyprland* ]]; then
    COMPOSITOR="hyprland"
elif [[ "${DESKTOP,,}" == *kde* || "${DESKTOP,,}" == *plasma* || -n "${KDE_FULL_SESSION:-}" ]]; then
    COMPOSITOR="kde"
elif [[ "${DESKTOP,,}" == *sway* ]]; then
    COMPOSITOR="sway"
fi

# Hyprland/Sway são wlroots: captura via grim. KDE usa spectacle.
if [[ "$COMPOSITOR" == "hyprland" || "$COMPOSITOR" == "sway" ]]; then
    command -v grim >/dev/null 2>&1 || need_pkgs+=(grim)
else
    command -v spectacle >/dev/null 2>&1 || need_pkgs+=(spectacle)
fi

if ((${#need_pkgs[@]})); then
    warn "Pacotes faltando: ${need_pkgs[*]}"
    if [[ $ASSUME_YES -eq 1 ]]; then
        answer=y
    else
        read -r -p "Instalar agora com pacman? [s/N] " answer
    fi
    if [[ "${answer,,}" == "s" || "${answer,,}" == "y" ]]; then
        sudo pacman -S --needed --noconfirm "${need_pkgs[@]}"
    else
        warn "Seguindo sem instalar. Recursos ligados a esses pacotes podem falhar."
    fi
fi

if ! command -v w0vncserver >/dev/null 2>&1; then
    fail "w0vncserver não encontrado. Instale tigervnc e rode de novo."
    exit 1
fi

mkdir -p "$CONFIG_DIR" "$DATA_DIR" "$STATE_DIR" "$UNIT_DIR"
chmod 700 "$CONFIG_DIR"

# ---------------------------------------------------------------------------
# 2. Senha VNC
# ---------------------------------------------------------------------------

if [[ -f "$VNC_PASSWD" && $RESET_VNC -eq 0 ]]; then
    ok "Senha VNC já existe em $VNC_PASSWD"
elif [[ -n "${CACHYREMOTE_VNC_PASSWORD:-}" ]]; then
    vnc_pw="${CACHYREMOTE_VNC_PASSWORD:0:8}"
    printf '%s' "$vnc_pw" | vncpasswd -f > "$VNC_PASSWD"
    chmod 600 "$VNC_PASSWD"
    unset vnc_pw
    ok "Senha VNC gravada (via CACHYREMOTE_VNC_PASSWORD)"
elif [[ -t 0 ]]; then
    say ""
    dim "O VNC clássico aceita no máximo 8 caracteres. Use algo simples de digitar no iPhone."
    while true; do
        read -r -s -p "Nova senha VNC (8 caracteres): " vnc_pw
        say ""
        read -r -s -p "Confirme a senha: " vnc_pw2
        say ""
        if [[ -z "$vnc_pw" ]]; then
            warn "A senha não pode ser vazia."
            continue
        fi
        if ((${#vnc_pw} > 8)); then
            warn "Máximo de 8 caracteres. Vou cortar para os 8 primeiros."
            vnc_pw="${vnc_pw:0:8}"
        fi
        if [[ "$vnc_pw" != "$vnc_pw2" ]]; then
            warn "As senhas não batem."
            continue
        fi
        break
    done
    printf '%s' "$vnc_pw" | vncpasswd -f > "$VNC_PASSWD"
    chmod 600 "$VNC_PASSWD"
    unset vnc_pw vnc_pw2
    ok "Senha VNC gravada"
else
    fail "Sem terminal interativo para pedir a senha VNC."
    dim  "Defina CACHYREMOTE_VNC_PASSWORD=abcdefgh e rode de novo."
    exit 1
fi

# ---------------------------------------------------------------------------
# 3. websockify em venv
# ---------------------------------------------------------------------------

VENV="$DATA_DIR/venv"
if [[ -x "$VENV/bin/websockify" ]]; then
    ok "websockify já instalado no venv"
else
    say ""
    say "Criando venv e instalando websockify…"
    python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet --upgrade pip
    "$VENV/bin/pip" install --quiet websockify
    ok "websockify instalado"
fi

# ---------------------------------------------------------------------------
# 4. Agente
# ---------------------------------------------------------------------------

if [[ ! -f "$SCRIPT_DIR/agent.py" ]]; then
    fail "agent.py não encontrado ao lado do setup.sh."
    exit 1
fi
install -m 0755 "$SCRIPT_DIR/agent.py" "$DATA_DIR/agent.py"
ok "agente copiado para $DATA_DIR/agent.py"

if [[ -f "$AGENT_JSON" && $NEW_TOKEN -eq 0 ]]; then
    TOKEN="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("token",""))' "$AGENT_JSON" 2>/dev/null || true)"
fi
if [[ -z "$TOKEN" ]]; then
    TOKEN="$(python3 -c 'import secrets;print(secrets.token_urlsafe(32))')"
fi

python3 - "$AGENT_JSON" "$TOKEN" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
token = sys.argv[2]
config = {}
if path.exists():
    try:
        config = json.loads(path.read_text())
    except Exception:
        config = {}
config.setdefault("bind", "0.0.0.0")
config.setdefault("port", 8765)
config.setdefault("allow_exec", False)
config["token"] = token
config.setdefault("screenshot_dir", str(Path.home() / "Pictures" / "CachyRemote"))
config.setdefault(
    "file_dirs",
    [str(Path.home() / "Pictures" / "CachyRemote"), "/tmp/cachyremote"],
)
path.write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n")
os.chmod(path, 0o600)
PY
ok "token/configuração em $AGENT_JSON"

# Wrapper do VNC: descobre o socket Wayland mesmo quando o serviço do systemd
# não herdou WAYLAND_DISPLAY da sessão gráfica.
cat > "$DATA_DIR/vnc-start.sh" <<'WRAP'
#!/usr/bin/env bash
set -euo pipefail

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    newest="$(ls -t "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null | head -n 1 || true)"
    if [[ -n "$newest" && -S "$newest" ]]; then
        export WAYLAND_DISPLAY="$(basename "$newest")"
    fi
fi

exec /usr/bin/w0vncserver \
    -rfbport 5900 \
    -localhost=1 \
    -SecurityTypes=VncAuth \
    -PasswordFile="$HOME/.config/cachyremote/vncpasswd" \
    -AlwaysShared=1 \
    -RememberDisplayChoice=Always \
    -FrameRate=45
WRAP
chmod 0755 "$DATA_DIR/vnc-start.sh"
ok "wrapper do VNC em $DATA_DIR/vnc-start.sh"

# Wrapper do agente: garante WAYLAND_DISPLAY (grim) e o barramento DBus
# (spectacle, notify-send, playerctl) quando o systemd não herdou a sessão.
cat > "$DATA_DIR/agent-start.sh" <<'WRAP'
#!/usr/bin/env bash
set -euo pipefail

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"

if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    newest="$(ls -t "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null | head -n 1 || true)"
    if [[ -n "$newest" && -S "$newest" ]]; then
        export WAYLAND_DISPLAY="$(basename "$newest")"
    fi
fi

exec /usr/bin/python3 "$HOME/.local/share/cachyremote/agent.py"
WRAP
chmod 0755 "$DATA_DIR/agent-start.sh"
ok "wrapper do agente em $DATA_DIR/agent-start.sh"

# ---------------------------------------------------------------------------
# 5. Serviços systemd de usuário
# ---------------------------------------------------------------------------

cat > "$UNIT_DIR/cachyremote-vnc.service" <<'UNIT'
[Unit]
Description=Cachy Remote — TigerVNC Wayland (w0vncserver)
After=graphical-session.target plasma-workspace.target
PartOf=graphical-session.target

[Service]
Type=simple
Environment=XDG_RUNTIME_DIR=%t
ExecStart=%h/.local/share/cachyremote/vnc-start.sh
Restart=on-failure
RestartSec=4

[Install]
WantedBy=default.target
UNIT

cat > "$UNIT_DIR/cachyremote-websockify.service" <<'UNIT'
[Unit]
Description=Cachy Remote — websockify (noVNC bridge)
After=cachyremote-vnc.service
Wants=cachyremote-vnc.service

[Service]
Type=simple
ExecStart=%h/.local/share/cachyremote/venv/bin/websockify --heartbeat=30 0.0.0.0:6080 localhost:5900
Restart=on-failure
RestartSec=4

[Install]
WantedBy=default.target
UNIT

cat > "$UNIT_DIR/cachyremote-agent.service" <<'UNIT'
[Unit]
Description=Cachy Remote — agente de atalhos
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment=PYTHONUNBUFFERED=1
ExecStart=%h/.local/share/cachyremote/agent-start.sh
Restart=on-failure
RestartSec=4

[Install]
WantedBy=default.target
UNIT

systemctl --user daemon-reload
systemctl --user enable cachyremote-vnc.service cachyremote-websockify.service cachyremote-agent.service >/dev/null
systemctl --user restart cachyremote-agent.service
systemctl --user restart cachyremote-websockify.service
systemctl --user restart cachyremote-vnc.service
ok "serviços ativados"

# ---------------------------------------------------------------------------
# 6. Resumo
# ---------------------------------------------------------------------------

sleep 1
AGENT_STATE="$(systemctl --user is-active cachyremote-agent.service || true)"
VNC_STATE="$(systemctl --user is-active cachyremote-vnc.service || true)"
WS_STATE="$(systemctl --user is-active cachyremote-websockify.service || true)"

IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit }}')"
[[ -z "$IP" ]] && IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[[ -z "$IP" ]] && IP="127.0.0.1"

MDNS=""
if command -v avahi-daemon >/dev/null 2>&1 || systemctl is-active --quiet avahi-daemon 2>/dev/null; then
    MDNS="$(hostname).local"
fi

say ""
say "────────────────────────────────────────────────────────"
say "${GREEN}Pronto!${RESET} Use estes dados no app Cachy Remote:"
say ""
say "  Endereço do PC : ${GREEN}${IP}${RESET}"
[[ -n "$MDNS" ]] && say "  Alternativa    : ${MDNS}"
say "  Porta VNC/WS   : 6080"
say "  Caminho WS     : /websockify"
say "  Porta do agente: 8765"
say "  Token          : ${GREEN}${TOKEN}${RESET}"
say "  Senha VNC      : a que você definiu neste script"
say "────────────────────────────────────────────────────────"
say ""
say "Status dos serviços:"
say "  vnc        ${VNC_STATE}"
say "  websockify ${WS_STATE}"
say "  agente     ${AGENT_STATE}"
say ""

if [[ "$VNC_STATE" != "active" ]]; then
    warn "O VNC não está ativo. Veja o log:"
    dim "  journalctl --user -u cachyremote-vnc -n 80 --no-pager"
fi

WANT_PORTAL=0
if [[ "$(systemctl --user is-active cachyremote-vnc.service 2>/dev/null)" == "active" ]]; then
    WANT_PORTAL=1
fi

if [[ $WANT_PORTAL -eq 1 ]]; then
    if [[ "$COMPOSITOR" == "kde" ]]; then
        say "${YELLOW}Primeira conexão:${RESET} o KDE vai pedir permissão para compartilhar a tela."
        say "No PC, escolha a tela inteira e permita. O TigerVNC lembra da escolha."
    elif [[ "$COMPOSITOR" == "hyprland" || "$COMPOSITOR" == "sway" ]]; then
        say "${YELLOW}Dica:${RESET} no Hyprland/Sway a captura usa os protocolos wlroots."
        say "Se o w0vncserver reclamar de protocolo, instale xdg-desktop-portal-hyprland e reinicie o serviço."
    else
        say "${YELLOW}Primeira conexão:${RESET} autorize o compartilhamento de tela se o sistema pedir."
    fi
    say ""
fi

if command -v ufw >/dev/null 2>&1 && sudo -n ufw status 2>/dev/null | grep -q "Status: active"; then
    dim "ufw ativo: libere as portas só na sua LAN (exemplo para 192.168.0.0/16):"
    dim "  sudo ufw allow from 192.168.0.0/16 to any port 6080 proto tcp"
    dim "  sudo ufw allow from 192.168.0.0/16 to any port 8765 proto tcp"
    say ""
fi
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
    dim "firewalld ativo: libere 6080/tcp e 8765/tcp na zona da LAN."
    say ""
fi

dim "Para rever o token:  python3 ~/.local/share/cachyremote/agent.py --print-token"
dim "Desinstalar:         ./uninstall.sh"
say ""
