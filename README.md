# Cachy Remote

Controle o seu PC CachyOS pelo iPhone: **tela ao vivo, teclado, mouse, atalhos, launcher de apps e Wake-on-LAN**, tudo pela rede local.

- App iOS 17+ em SwiftUI (iPhone 15 testado) — instalado como `.ipa` não assinado via **SideStore**.
- Tela ao vivo com **TigerVNC `w0vncserver`** (Wayland) + **websockify** + **noVNC** dentro de um `WKWebView`.
- Agente Python local para abrir apps, travar, capturar tela, volume/mídia, energia e atalhos personalizados.
- Sem nuvem, sem telemetria, sem conta. Senha e token ficam no Keychain do iPhone.

```
iPhone (Cachy Remote)                PC CachyOS
┌───────────────────────┐            ┌──────────────────────────────┐
│ SwiftUI               │  ws://6080 │ websockify → w0vncserver     │
│  WKWebView + noVNC ───┼───────────▶│   (TigerVNC, Wayland)        │
│                       │            │                              │
│  AgentClient ─────────┼── http ───▶│ agente.py :8765 (Bearer)     │
│  (atalhos, apps)      │   8765     │   apps, lock, screenshot…    │
└───────────────────────┘            └──────────────────────────────┘
```

## Requisitos

- **iPhone** com iOS 17 ou mais novo e [SideStore](https://sidestore.io/) configurado.
- **PC CachyOS** com sessão Wayland (Hyprland ou KDE Plasma 6) e a mesma rede Wi-Fi/cabo do iPhone.
- Portas **6080** (WebSocket da tela) e **8765** (agente) acessíveis só na LAN.
- Opcional: **Tailscale** nos dois aparelhos para acesso fora de casa. Não abra portas no roteador.

## 1. Configurar o PC

```bash
git clone https://github.com/thomaz843/CachyRemote.git
cd CachyRemote/pc-agent
chmod +x setup.sh
./setup.sh
```

O script:

1. instala o que falta (`tigervnc`, `grim` ou `spectacle`, `playerctl`, `libnotify`, `wireplumber`) via `pacman`;
2. cria a **senha VNC** (máximo 8 caracteres — limite do VNC clássico);
3. instala o **websockify** num venv em `~/.local/share/cachyremote/venv`;
4. copia o agente e gera um **token** em `~/.config/cachyremote/agent.json`;
5. ativa três serviços de usuário: `cachyremote-vnc`, `cachyremote-websockify`, `cachyremote-agent`;
6. imprime **IP, portas, token** e o status dos serviços.

No fim, anote o token. Para vê-lo de novo:

```bash
python3 ~/.local/share/cachyremote/agent.py --print-token
```

### Primeira conexão

- **KDE Plasma 6:** na primeira conexão o KDE pede autorização para compartilhar a tela. Escolha a tela inteira e permita; o TigerVNC lembra (`RememberDisplayChoice=Always`).
- **Hyprland/Sway:** a captura usa os protocolos wlroots (`wlr-screencopy` + `virtual-keyboard`/`virtual-pointer`). Não há diálogo de portal. Se o serviço reclamar, instale `xdg-desktop-portal-hyprland`.

Status e logs:

```bash
systemctl --user status cachyremote-vnc cachyremote-websockify cachyremote-agent
journalctl --user -u cachyremote-vnc -n 80 --no-pager
```

### Firewall

Libere as portas apenas para a sua rede. Exemplos:

```bash
# ufw
sudo ufw allow from 192.168.0.0/16 to any port 6080 proto tcp
sudo ufw allow from 192.168.0.0/16 to any port 8765 proto tcp

# firewalld (zona da LAN)
sudo firewall-cmd --permanent --add-port=6080/tcp
sudo firewall-cmd --permanent --add-port=8765/tcp
sudo firewall-cmd --reload
```

## 2. Instalar o app no iPhone

Baixe o `.ipa` mais recente em **Actions → Build unsigned IPA → Artifacts → `CachyRemote-unsigned-ipa`** (ou compile você mesmo, veja abaixo).

1. Abra o SideStore → **My Apps** → `+` → escolha o `.ipa`.
2. Autorize o app com o seu Apple ID (o SideStore re-assina).
3. Na primeira abertura, aceite **Rede Local** e permita notificações se quiser os avisos de captura.

Limite do SideStore: o app precisa ser renovado a cada 7 dias (o SideStore faz isso automaticamente em segundo plano).

## 3. Usar

1. Toque em **+** e preencha:
   - **Endereço:** IP mostrado pelo `setup.sh` (ex.: `192.168.0.42`) ou `seu-pc.local`;
   - **Porta VNC:** `6080`;
   - **Caminho WebSocket:** `/websockify`;
   - **Senha VNC:** a que você definiu;
   - **Porta do agente:** `8765`;
   - **Token:** o do `setup.sh`;
   - **MAC:** opcional, para Wake-on-LAN.
2. Toque em **Testar agente** para validar IP + token.
3. Abra o PC e use a tela:
   - **1 dedo:** clique/toque; arraste para mover/arrastar.
   - **2 dedos:** rolagem.
   - **3 dedos (toque):** botão do meio.
   - **Toque longo:** clique direito.
   - **Pinça:** Ctrl + rolagem (zoom).
4. Barra inferior: **Teclado**, **Texto**, **Apps**, **Atalhos**, **Mais**.
5. Botão flutuante **⚡**: atalhos rápidos (travar, terminal, screenshot, workspaces, desligar…).

### Teclado

Teclas `Ctrl/Alt/Shift/Super` são **latched**: toque para ativar, toque na tecla, e o modificador é liberado. Use **Soltar** para liberar tudo ou **⌫** para limpar.

### Enviar texto

A aba **Texto** digita no PC com opção **Enviar ao digitar** (diff inteligente), além de **Colar no PC** (Ctrl+V) e **Colar do iPhone**.

### Atalhos rápidos

Padrão: Travar, Terminal, Arquivos, Navegador, Captura, Área de trabalho (`super+d`), Visão geral (`super+w`), Workspace 1–2, Play/Pause, Mudo, Reiniciar, Desligar.

Cada atalho é um dos três tipos:

| Tipo | Payload | Exemplo |
| --- | --- | --- |
| Agente | `ação` ou `ação:arg` | `lock`, `launch:org.kde.konsole`, `screenshot` |
| Teclas | combinação com `+` | `ctrl+alt+t`, `super+shift+left`, `f5` |
| Texto | texto literal | `sudo pacman -Syu\n` |

Ações do agente: `lock`, `logout`, `suspend`, `reboot`, `shutdown`, `screenshot`, `volume_up`, `volume_down`, `mute`, `media_play_pause`, `media_next`, `media_prev`, `media_stop`, `launch:<id>`, `open:<url>`, `notify:<texto>` e `exec:<comando>` (só com `allow_exec: true`).

### Launcher de apps

Lê os `.desktop` de `/usr/share/applications`, `~/.local/share/applications` e Flatpak, mostra ícones reais (convertidos no PC) e abre com `gio launch`. Segure um app para **fixar nos atalhos**.

### Captura de tela

O atalho **Captura** roda `grim` (Hyprland/Sway) ou `spectacle` (KDE), baixa o PNG e permite **salvar em Fotos**, **copiar** ou **compartilhar**.

### Wake-on-LAN

Preencha o MAC no cadastro e use **Acordar** (menu de contexto do PC ou atalho). Requer WoL/WoWLAN habilitado na BIOS e na placa.

## Segurança

- `ws://` na LAN, autenticado por **VNC Auth**. Para fora de casa use **Tailscale** (recomendado) ou coloque TLS no websockify e ative `wss://` no app.
- O agente exige `Authorization: Bearer <token>` em todas as rotas e só serve arquivos dentro dos diretórios permitidos (`~/Pictures/CachyRemote`, `/tmp/cachyremote`).
- `exec` é **desligado** por padrão. Se ligar, saiba que qualquer um com o token pode rodar comandos.
- O token fica em `~/.config/cachyremote/agent.json` (modo `0600`) e no Keychain do iPhone.
- **Não exponha** 6080/8765 na internet. O VNC clássico não é TLS e a senha tem 8 caracteres.

## Compilar o `.ipa`

### GitHub Actions (recomendado no Linux)

```bash
git init
git add .
git commit -m "Cachy Remote"
git remote add origin https://github.com/<seu-usuario>/CachyRemote.git
git push -u origin main
```

O workflow `.github/workflows/build-ipa.yml` roda em `macos-15`, instala o XcodeGen e publica o artefato `CachyRemote-unsigned-ipa`.

### Localmente (macOS)

```bash
brew install xcodegen
./build.sh            # usa o bundle web já gerado
./build.sh --web      # reconstrói o noVNC antes (npm ci && npm run build)
```

Saída: `dist/CachyRemote-unsigned.ipa`.

### Estrutura

```
App/                    SwiftUI + ponte JS ↔ WKWebView
  Resources/web/        index.html do noVNC (gerado, autocontido)
web/                    fonte do bundle (entry.js, template, build-web.mjs)
pc-agent/               agent.py, setup.sh, uninstall.sh
Support/                Info.plist, xtool-Info.plist
project.yml             especificação do XcodeGen
build.sh                build + empacotamento do .ipa
```

## Solução de problemas

| Sintoma | O que fazer |
| --- | --- |
| Tela preta / não conecta | `systemctl --user status cachyremote-vnc cachyremote-websockify`; veja `journalctl --user -u cachyremote-vnc -n 80`. |
| `Failed to connect to Wayland server` | O serviço não achou o socket. Rode `echo $WAYLAND_DISPLAY` na sessão e reinicie `cachyremote-vnc`. |
| Diálogo do portal não aparece (KDE) | Reinicie `cachyremote-vnc` e aprove no PC. `w0vncserver-forget` reseta a escolha. |
| Hyprland: protocolo indisponível | Instale `xdg-desktop-portal-hyprland` e `grim`; reinicie o serviço. |
| Agente responde 401 | Token diferente. Rode `--print-token`, atualize no app e toque em **Testar agente**. |
| Atalhos de app não abrem | Teste no PC: `gio launch /usr/share/applications/org.kde.konsole.desktop`. |
| VNC recusa senha | Máximo de 8 caracteres. Rode `./setup.sh --reset-vnc`. |
| Fora de casa não conecta | Use Tailscale; confirme que o firewall libera as portas na interface `tailscale0`. |
| SideStore diz “unable to install” | Renove o certificado no SideStore e reinstale o `.ipa`. |

Para remover os serviços do PC:

```bash
./pc-agent/uninstall.sh
```

## Limites conhecidos

- Sem áudio remoto (noVNC não transporta som).
- VNC Auth usa senha de até 8 caracteres; para TLS, configure um proxy `wss://` e ative a opção no app.
- O launcher mostra apps `.desktop`; apps sem entrada no menu precisam de um atalho `exec`.
- Renovação de 7 dias é imposta pelo iOS/SideStore, não pelo app.

## Créditos e licenças

- [noVNC](https://github.com/novnc/noVNC) 1.7.0 — MPL-2.0.
- [TigerVNC](https://tigervnc.org/) — GPL-2.0.
- [websockify](https://github.com/novnc/websockify) — LGPL-3.0.
- Cachy Remote — uso pessoal, sem telemetria.
