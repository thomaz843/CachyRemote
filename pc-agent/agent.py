#!/usr/bin/env python3
"""Cachy Remote — agente local para o CachyOS.

Expõe uma API HTTP mínima, autenticada por token, para o app Cachy Remote
executar atalhos no PC: abrir apps, travar, capturar tela, volume, mídia,
energia e arquivos de captura.

Só usa a biblioteca padrão do Python. Nenhuma porta é aberta além da
configurada, e execução de comandos arbitrários fica desligada por padrão.
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import mimetypes
import os
import re
import shlex
import shutil
import socket
import stat
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

VERSION = "1.0.0"
HOME = Path.home()
CONFIG_PATH = Path(
    os.environ.get("CACHYREMOTE_AGENT_CONFIG", HOME / ".config" / "cachyremote" / "agent.json")
)
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "cachyremote"
SCREENSHOT_DIR = HOME / "Pictures" / "CachyRemote"

DEFAULT_CONFIG = {
    "bind": "0.0.0.0",
    "port": 8765,
    "token": "",
    "allow_exec": False,
    "screenshot_dir": str(SCREENSHOT_DIR),
    "file_dirs": [str(SCREENSHOT_DIR), "/tmp/cachyremote"],
}

APP_DIRS = [
    HOME / ".local" / "share" / "applications",
    Path("/usr/local/share/applications"),
    Path("/usr/share/applications"),
    Path("/var/lib/flatpak/exports/share/applications"),
    HOME / ".local" / "share" / "flatpak" / "exports" / "share" / "applications",
]

ICON_ROOTS = [
    HOME / ".local" / "share" / "icons",
    Path("/usr/share/icons"),
    Path("/usr/share/pixmaps"),
    Path("/var/lib/flatpak/exports/share/icons"),
]

SAFE_ACTIONS = {
    "lock",
    "logout",
    "suspend",
    "reboot",
    "shutdown",
    "screenshot",
    "volume_up",
    "volume_down",
    "mute",
    "media_play_pause",
    "media_next",
    "media_prev",
    "media_stop",
}


# ---------------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------------


def log(message: str) -> None:
    stamp = time.strftime("%H:%M:%S")
    print(f"[{stamp}] {message}", file=sys.stderr, flush=True)


def load_config() -> dict:
    config = dict(DEFAULT_CONFIG)
    if CONFIG_PATH.exists():
        try:
            data = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                config.update({k: v for k, v in data.items() if v is not None})
        except (json.JSONDecodeError, OSError) as exc:
            log(f"configuração ilegível em {CONFIG_PATH}: {exc}")
    config["file_dirs"] = [str(Path(p).expanduser()) for p in config.get("file_dirs", [])]
    config["screenshot_dir"] = str(Path(config.get("screenshot_dir", SCREENSHOT_DIR)).expanduser())
    return config


def which(*names: str) -> str | None:
    for name in names:
        found = shutil.which(name)
        if found:
            return found
    return None


def run(cmd: list[str], timeout: float = 15.0) -> tuple[bool, str]:
    try:
        result = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
            text=True,
            check=False,
        )
        return result.returncode == 0, (result.stdout or "").strip()
    except FileNotFoundError:
        return False, f"{cmd[0]} não encontrado"
    except subprocess.TimeoutExpired:
        return False, f"{cmd[0]} demorou demais"
    except OSError as exc:
        return False, str(exc)


def spawn(cmd: list[str]) -> None:
    subprocess.Popen(
        cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        stdin=subprocess.DEVNULL,
        start_new_session=True,
    )


def desktop_environment() -> str:
    return os.environ.get("XDG_CURRENT_DESKTOP", "") or os.environ.get("DESKTOP_SESSION", "")


# ---------------------------------------------------------------------------
# Ações
# ---------------------------------------------------------------------------


def action_lock() -> dict:
    for locker in ("hyprlock", "swaylock-effects", "swaylock"):
        if which(locker):
            spawn([locker])
            return {"ok": True, "message": "Sessão travada"}
    ok, out = run(["loginctl", "lock-session"])
    return {"ok": ok, "message": "Sessão travada" if ok else f"Falha ao travar: {out}"}


def action_logout() -> dict:
    qdbus = which("qdbus6", "qdbus")
    if qdbus:
        ok, out = run([qdbus, "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logout"])
        if ok:
            return {"ok": True, "message": "Saindo da sessão"}
    ok, out = run(["loginctl", "terminate-session", os.environ.get("XDG_SESSION_ID", "")])
    return {"ok": ok, "message": "Saindo da sessão" if ok else f"Falha ao sair: {out}"}


def action_suspend() -> dict:
    ok, out = run(["systemctl", "suspend"])
    return {"ok": ok, "message": "Suspendendo" if ok else f"Falha ao suspender: {out}"}


def action_reboot() -> dict:
    ok, out = run(["systemctl", "reboot"])
    return {"ok": ok, "message": "Reiniciando" if ok else f"Falha ao reiniciar: {out}"}


def action_shutdown() -> dict:
    ok, out = run(["systemctl", "poweroff"])
    return {"ok": ok, "message": "Desligando" if ok else f"Falha ao desligar: {out}"}


def screenshot_path(directory: Path) -> Path:
    directory.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    return directory / f"cachyremote-{stamp}.png"


def action_screenshot(config: dict) -> dict:
    directory = Path(config["screenshot_dir"])
    target = screenshot_path(directory)
    desktop = desktop_environment().lower()

    builders = {
        "grim": lambda: ["grim", str(target)],
        "spectacle": lambda: ["spectacle", "-b", "-n", "-f", "-o", str(target)],
        "gnome-screenshot": lambda: ["gnome-screenshot", "-f", str(target)],
        "scrot": lambda: ["scrot", "-o", str(target)],
        "import": lambda: ["import", "-window", "root", str(target)],
    }

    if "hyprland" in desktop or "sway" in desktop:
        order = ["grim", "spectacle", "gnome-screenshot", "scrot", "import"]
    else:
        order = ["spectacle", "grim", "gnome-screenshot", "import", "scrot"]

    tools = [builders[name]() for name in order if which(name)]
    if not tools:
        return {
            "ok": False,
            "message": "Nenhuma ferramenta de captura encontrada (instale grim ou spectacle).",
        }

    for cmd in tools:
        ok, out = run(cmd, timeout=25)
        # Alguns capturadores retornam antes do arquivo ser escrito.
        for _ in range(20):
            if target.exists() and target.stat().st_size > 0:
                return {
                    "ok": True,
                    "message": "Captura salva",
                    "path": str(target),
                }
            time.sleep(0.15)
        log(f"captura falhou com {cmd[0]}: {out}")

    return {"ok": False, "message": "Não consegui capturar a tela."}


def _volume(delta: str | None) -> dict:
    if which("wpctl"):
        target = "@DEFAULT_AUDIO_SINK@"
        cmd = ["wpctl", "set-mute", target, "toggle"] if delta is None else [
            "wpctl",
            "set-volume",
            target,
            delta,
        ]
        ok, out = run(cmd)
        return {"ok": ok, "message": "Volume ajustado" if ok else f"Falha: {out}"}
    if which("pamixer"):
        cmd = ["pamixer", "-t"] if delta is None else ["pamixer", "--" + ("increase" if delta.endswith("+") else "decrease"), "5"]
        ok, out = run(cmd)
        return {"ok": ok, "message": "Volume ajustado" if ok else f"Falha: {out}"}
    if which("amixer"):
        arg = "toggle" if delta is None else ("5%+" if delta.endswith("+") else "5%-")
        ok, out = run(["amixer", "-q", "sset", "Master", arg])
        return {"ok": ok, "message": "Volume ajustado" if ok else f"Falha: {out}"}
    return {"ok": False, "message": "Nenhum controle de volume encontrado (instale wireplumber/pamixer)."}


def action_volume_up() -> dict:
    return _volume("5%+")


def action_volume_down() -> dict:
    return _volume("5%-")


def action_mute() -> dict:
    return _volume(None)


def _media(command: str) -> dict:
    if not which("playerctl"):
        return {"ok": False, "message": "playerctl não encontrado (instale playerctl)."}
    ok, out = run(["playerctl", command])
    return {"ok": ok, "message": "Feito" if ok else f"Falha: {out}"}


def action_media_play_pause() -> dict:
    return _media("play-pause")


def action_media_next() -> dict:
    return _media("next")


def action_media_prev() -> dict:
    return _media("previous")


def action_media_stop() -> dict:
    return _media("stop")


def find_desktop_file(app_id: str) -> Path | None:
    name = app_id.strip()
    if name.endswith(".desktop"):
        candidates = [Path(name)] if name.startswith("/") else []
        candidates += [directory / name for directory in APP_DIRS]
        for candidate in candidates:
            if candidate.exists():
                return candidate
        return None
    for directory in APP_DIRS:
        candidate = directory / f"{name}.desktop"
        if candidate.exists():
            return candidate
    return None


def action_launch(arg: str | None) -> dict:
    if not arg:
        return {"ok": False, "message": "Informe o app: launch:<id-do-.desktop>"}
    desktop = find_desktop_file(arg)
    if desktop is None:
        return {"ok": False, "message": f"App não encontrado: {arg}"}
    gio = which("gio")
    if gio:
        spawn([gio, "launch", str(desktop)])
        return {"ok": True, "message": f"Abrindo {desktop.stem}"}
    gtk_launch = which("gtk-launch")
    if gtk_launch:
        spawn([gtk_launch, desktop.stem])
        return {"ok": True, "message": f"Abrindo {desktop.stem}"}
    kioclient = which("kioclient6", "kioclient5", "kioclient")
    if kioclient:
        spawn([kioclient, "exec", str(desktop)])
        return {"ok": True, "message": f"Abrindo {desktop.stem}"}
    return {"ok": False, "message": "Nenhum lançador disponível (instale glib2)."}


def action_open(arg: str | None) -> dict:
    if not arg:
        return {"ok": False, "message": "Informe a URL ou caminho."}
    opener = which("xdg-open")
    if not opener:
        return {"ok": False, "message": "xdg-open não encontrado."}
    spawn([opener, arg])
    return {"ok": True, "message": "Abrindo"}


def action_notify(arg: str | None) -> dict:
    text = (arg or "Cachy Remote").strip() or "Cachy Remote"
    if not which("notify-send"):
        return {"ok": False, "message": "notify-send não encontrado (instale libnotify)."}
    ok, out = run(["notify-send", "Cachy Remote", text])
    return {"ok": ok, "message": "Notificação enviada" if ok else f"Falha: {out}"}


def action_exec(arg: str | None, config: dict) -> dict:
    if not config.get("allow_exec"):
        return {
            "ok": False,
            "message": "exec está desligado. Ative allow_exec em agent.json se souber o que está fazendo.",
        }
    if not arg:
        return {"ok": False, "message": "Informe o comando."}
    try:
        argv = shlex.split(arg)
    except ValueError as exc:
        return {"ok": False, "message": f"Comando inválido: {exc}"}
    if not argv:
        return {"ok": False, "message": "Comando vazio."}
    ok, out = run(argv, timeout=30)
    return {"ok": ok, "message": out[:800] if out else ("Feito" if ok else "Falhou")}


ACTION_TABLE = {
    "lock": lambda _arg, _cfg: action_lock(),
    "logout": lambda _arg, _cfg: action_logout(),
    "suspend": lambda _arg, _cfg: action_suspend(),
    "reboot": lambda _arg, _cfg: action_reboot(),
    "shutdown": lambda _arg, _cfg: action_shutdown(),
    "screenshot": lambda _arg, cfg: action_screenshot(cfg),
    "volume_up": lambda _arg, _cfg: action_volume_up(),
    "volume_down": lambda _arg, _cfg: action_volume_down(),
    "mute": lambda _arg, _cfg: action_mute(),
    "media_play_pause": lambda _arg, _cfg: action_media_play_pause(),
    "media_next": lambda _arg, _cfg: action_media_next(),
    "media_prev": lambda _arg, _cfg: action_media_prev(),
    "media_stop": lambda _arg, _cfg: action_media_stop(),
    "launch": lambda arg, _cfg: action_launch(arg),
    "open": lambda arg, _cfg: action_open(arg),
    "notify": lambda arg, _cfg: action_notify(arg),
    "exec": lambda arg, cfg: action_exec(arg, cfg),
}


# ---------------------------------------------------------------------------
# Apps e ícones
# ---------------------------------------------------------------------------


def parse_desktop(path: Path) -> dict | None:
    try:
        raw = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None

    localized = {}
    plain = {}
    in_entry = False
    for line in raw.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            in_entry = stripped == "[Desktop Entry]"
            continue
        if not in_entry or "=" not in stripped:
            continue
        key, value = stripped.split("=", 1)
        if "[" in key:
            base, _, locale = key.partition("[")
            localized.setdefault(base, {})[locale.rstrip("]")] = value
        else:
            plain[key] = value

    if plain.get("Type") != "Application":
        return None
    if plain.get("NoDisplay", "").lower() == "true":
        return None
    if plain.get("Hidden", "").lower() == "true":
        return None
    if not plain.get("Exec"):
        return None

    def pick(key: str) -> str | None:
        options = localized.get(key, {})
        for locale in ("pt_BR", "pt", "en_US", "en", "C"):
            if locale in options:
                return options[locale]
        for value in options.values():
            return value
        return plain.get(key)

    name = pick("Name")
    if not name:
        return None

    return {
        "id": path.stem,
        "name": name,
        "comment": pick("Comment"),
        "icon": plain.get("Icon"),
        "terminal": plain.get("Terminal", "").lower() == "true",
        "path": str(path),
    }


_apps_cache: tuple[float, list[dict]] | None = None


def scan_apps() -> list[dict]:
    global _apps_cache
    now = time.time()
    if _apps_cache and now - _apps_cache[0] < 30:
        return _apps_cache[1]

    seen: dict[str, dict] = {}
    # Prioridade: usuário sobrescreve sistema.
    for directory in reversed(APP_DIRS):
        if not directory.is_dir():
            continue
        for entry in sorted(directory.glob("*.desktop")):
            parsed = parse_desktop(entry)
            if not parsed:
                continue
            seen[parsed["id"]] = parsed

    apps = sorted(seen.values(), key=lambda item: (item["name"].casefold(), item["id"]))
    _apps_cache = (now, apps)
    return apps


_icon_index: dict[str, list[Path]] | None = None
_converted: dict[str, Path] = {}


def build_icon_index() -> dict[str, list[Path]]:
    global _icon_index
    if _icon_index is not None:
        return _icon_index

    index: dict[str, list[Path]] = {}
    extensions = {".png", ".svg", ".xpm", ".jpg"}
    for root in ICON_ROOTS:
        if not root.is_dir():
            continue
        try:
            for dirpath, dirnames, filenames in os.walk(root):
                # Evita temas enormes/irrelevantes que só têm cursor.
                dirnames[:] = [d for d in dirnames if d not in {"cursors", "cursor"}]
                for filename in filenames:
                    path = Path(dirpath) / filename
                    if path.suffix.lower() not in extensions:
                        continue
                    index.setdefault(path.stem, []).append(path)
        except OSError:
            continue

    _icon_index = index
    return index


def _icon_rank(path: Path) -> tuple[int, int]:
    # Prefere PNG grande; SVG fica atrás porque precisa converter.
    score = 0
    for part in path.parts:
        match = re.match(r"^(\d+)x(\d+)$", part)
        if match:
            score = max(score, int(match.group(1)))
    if path.suffix.lower() == ".svg":
        return (1, score)
    if path.suffix.lower() == ".png":
        return (3, score)
    return (2, score)


def resolve_icon(name: str | None) -> Path | None:
    if not name:
        return None
    candidate = Path(name)
    if candidate.is_absolute():
        return candidate if candidate.is_file() else None
    if candidate.suffix.lower() in {".png", ".svg", ".xpm", ".jpg"}:
        stem = candidate.stem
    else:
        stem = name
    index = build_icon_index()
    matches = index.get(stem)
    if not matches:
        return None
    return max(matches, key=_icon_rank)


def convert_icon(path: Path) -> Path | None:
    if path.suffix.lower() == ".png":
        return path

    cache_key = hashlib.sha1(f"{path}:{path.stat().st_mtime}".encode()).hexdigest()[:16]
    cached = _converted.get(cache_key)
    if cached and cached.exists():
        return cached

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    target = CACHE_DIR / f"{cache_key}.png"

    converters = []
    if which("rsvg-convert"):
        converters.append(["rsvg-convert", "-w", "128", "-h", "128", "-o", str(target), str(path)])
    if which("magick"):
        converters.append(["magick", str(path), "-resize", "128x128", str(target)])
    if which("convert"):
        converters.append(["convert", str(path), "-resize", "128x128", str(target)])
    if which("inkscape"):
        converters.append(
            ["inkscape", str(path), "--export-type=png", "--export-width=128", f"--export-filename={target}"]
        )

    for cmd in converters:
        ok, _ = run(cmd, timeout=15)
        if ok and target.exists() and target.stat().st_size > 0:
            _converted[cache_key] = target
            return target

    # Sem conversor, SVG não serve para o UIImage do iOS.
    return None


# ---------------------------------------------------------------------------
# Arquivos
# ---------------------------------------------------------------------------


def within(path: Path, roots: list[Path]) -> bool:
    try:
        resolved = path.resolve()
    except OSError:
        return False
    for root in roots:
        try:
            resolved.relative_to(root.resolve())
            return True
        except ValueError:
            continue
    return False


# ---------------------------------------------------------------------------
# HTTP
# ---------------------------------------------------------------------------


class Handler(BaseHTTPRequestHandler):
    server_version = f"CachyRemote/{VERSION}"
    protocol_version = "HTTP/1.1"

    config: dict = DEFAULT_CONFIG

    # Silencia o log padrão (uma linha por request polui o journal).
    def log_message(self, fmt: str, *args) -> None:  # noqa: A003
        log(f"{self.address_string()} {fmt % args}")

    # -- auth ---------------------------------------------------------------

    def authorized(self) -> bool:
        token = str(self.config.get("token") or "")
        if not token:
            self.send_json(403, {"ok": False, "message": "Agente sem token configurado."})
            return False
        header = self.headers.get("Authorization", "")
        if not header.startswith("Bearer "):
            self.send_json(401, {"ok": False, "message": "Token ausente."})
            return False
        provided = header[7:].strip()
        if not hmac.compare_digest(provided.encode("utf-8", "ignore"), token.encode("utf-8", "ignore")):
            self.send_json(401, {"ok": False, "message": "Token inválido."})
            return False
        return True

    # -- responses ----------------------------------------------------------

    def send_json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def send_bytes(self, status: int, body: bytes, content_type: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    # -- routes -------------------------------------------------------------

    def do_GET(self) -> None:  # noqa: N802
        parsed = urlparse(self.path)
        route = parsed.path.rstrip("/") or "/"

        if route == "/health":
            # Exige token também aqui: o teste do app valida o token de verdade.
            if not self.authorized():
                return
            self.send_json(
                200,
                {
                    "ok": True,
                    "hostname": socket.gethostname(),
                    "user": os.environ.get("USER") or HOME.name,
                    "desktop": desktop_environment(),
                    "version": VERSION,
                },
            )
            return

        if not self.authorized():
            return

        if route == "/apps":
            self.send_json(200, {"ok": True, "apps": scan_apps()})
            return

        if route == "/icon":
            query = parse_qs(parsed.query)
            app_id = (query.get("id") or [""])[0]
            app = next((item for item in scan_apps() if item["id"] == app_id), None)
            icon = resolve_icon(app["icon"] if app else app_id)
            if icon is None:
                self.send_json(404, {"ok": False, "message": "Ícone não encontrado."})
                return
            converted = convert_icon(icon)
            if converted is None:
                self.send_json(404, {"ok": False, "message": "Não consegui converter o ícone."})
                return
            try:
                data = converted.read_bytes()
            except OSError as exc:
                self.send_json(500, {"ok": False, "message": str(exc)})
                return
            self.send_bytes(200, data, "image/png")
            return

        if route == "/file":
            query = parse_qs(parsed.query)
            raw = (query.get("path") or [""])[0]
            path = Path(unquote(raw))
            roots = [Path(p) for p in self.config.get("file_dirs", [])]
            if not path.is_absolute() or not within(path, roots):
                self.send_json(403, {"ok": False, "message": "Caminho não permitido."})
                return
            if not path.is_file():
                self.send_json(404, {"ok": False, "message": "Arquivo não encontrado."})
                return
            try:
                data = path.read_bytes()
            except OSError as exc:
                self.send_json(500, {"ok": False, "message": str(exc)})
                return
            mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
            self.send_bytes(200, data, mime)
            return

        if route == "/actions":
            self.send_json(200, {"ok": True, "actions": sorted(ACTION_TABLE)})
            return

        self.send_json(404, {"ok": False, "message": "Rota não encontrada."})

    def do_POST(self) -> None:  # noqa: N802
        parsed = urlparse(self.path)
        route = parsed.path.rstrip("/") or "/"
        if route != "/action":
            self.send_json(404, {"ok": False, "message": "Rota não encontrada."})
            return
        if not self.authorized():
            return

        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > 64 * 1024:
            self.send_json(400, {"ok": False, "message": "Corpo inválido."})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except (json.JSONDecodeError, UnicodeDecodeError):
            self.send_json(400, {"ok": False, "message": "JSON inválido."})
            return
        if not isinstance(payload, dict):
            self.send_json(400, {"ok": False, "message": "JSON inválido."})
            return

        action = str(payload.get("action") or "").strip()
        arg = payload.get("arg")
        arg = str(arg) if arg is not None else None

        handler = ACTION_TABLE.get(action)
        if handler is None:
            self.send_json(400, {"ok": False, "message": f"Ação desconhecida: {action}"})
            return

        try:
            result = handler(arg, self.config)
        except Exception as exc:  # noqa: BLE001 — nunca derruba o servidor
            log(f"ação {action} falhou: {exc}")
            result = {"ok": False, "message": f"Erro interno: {exc}"}

        self.send_json(200, result)


# ---------------------------------------------------------------------------
# Bootstrap
# ---------------------------------------------------------------------------


def generate_token() -> str:
    import secrets

    return secrets.token_urlsafe(32)


def ensure_config() -> dict:
    config = load_config()
    if not config.get("token"):
        config["token"] = generate_token()
        CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
        CONFIG_PATH.write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        CONFIG_PATH.chmod(stat.S_IRUSR | stat.S_IWUSR)
        log(f"token novo gravado em {CONFIG_PATH}")
    return config


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Agente do Cachy Remote")
    parser.add_argument("--port", type=int, help="porta HTTP (padrão: do agent.json)")
    parser.add_argument("--bind", help="endereço de escuta (padrão: 0.0.0.0)")
    parser.add_argument("--print-token", action="store_true", help="mostra o token e sai")
    parser.add_argument("--new-token", action="store_true", help="gera um token novo e sai")
    parser.add_argument("--check", action="store_true", help="testa dependências e sai")
    args = parser.parse_args(argv)

    if args.print_token:
        print(ensure_config().get("token", ""))
        return 0

    if args.new_token:
        config = load_config()
        config["token"] = generate_token()
        CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
        CONFIG_PATH.write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        CONFIG_PATH.chmod(stat.S_IRUSR | stat.S_IWUSR)
        print(config["token"])
        return 0

    config = ensure_config()
    if args.port:
        config["port"] = args.port
    if args.bind:
        config["bind"] = args.bind

    if args.check:
        print(f"token: {config['token'][:4]}… ({len(config['token'])} caracteres)")
        for name in ("loginctl", "spectacle", "playerctl", "wpctl", "gio", "notify-send"):
            print(f"{name:12} {'ok' if which(name) else 'faltando'}")
        print(f"apps encontrados: {len(scan_apps())}")
        return 0

    if not config.get("token"):
        log("sem token; rode com --new-token depois de editar o agent.json")
        return 2

    Handler.config = config
    bind = str(config.get("bind") or "0.0.0.0")
    port = int(config.get("port") or 8765)

    try:
        server = ThreadingHTTPServer((bind, port), Handler)
    except OSError as exc:
        log(f"não consegui escutar em {bind}:{port}: {exc}")
        return 1

    server.daemon_threads = True
    log(f"Cachy Remote agente {VERSION} em http://{bind}:{port}")
    log(f"config: {CONFIG_PATH}")
    log(f"desktop: {desktop_environment() or 'desconhecido'} · apps: {len(scan_apps())}")
    if config.get("allow_exec"):
        log("AVISO: exec arbitrário está LIGADO")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        log("encerrando")
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
