import SwiftUI
import UIKit

struct SetupGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied: String?

    private let repo = "https://github.com/thomaz843/CachyRemote"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    intro

                    GuideStep(number: 1, title: "Prepare o CachyOS", symbol: "terminal") {
                        Text("No PC, com KDE Plasma 6 em Wayland, rode o instalador. Ele configura o VNC, o websockify e o agente.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                        CodeBlock(code: """
                        git clone \(repo).git
                        cd CachyRemote/pc-agent
                        chmod +x setup.sh
                        ./setup.sh
                        """, copied: $copied)
                        Text("O script instala tigervnc, cria a senha VNC, gera um token e ativa três serviços de usuário. No fim ele mostra o IP, a URL WebSocket e o token.")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }

                    GuideStep(number: 2, title: "Aprove a captura de tela", symbol: "rectangle.on.rectangle") {
                        Text("Na primeira conexão, o KDE mostra um diálogo de compartilhamento de tela no PC. Escolha a tela inteira e permita. O TigerVNC guarda essa escolha.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                        Text("Se o diálogo não aparecer, rode no PC:")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                        CodeBlock(code: "journalctl --user -u cachyremote-vnc -n 80 --no-pager", copied: $copied)
                    }

                    GuideStep(number: 3, title: "Adicione o PC no app", symbol: "plus.circle") {
                        Text("Toque em + e preencha:")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 6) {
                            GuideBullet(text: "Endereço: o IP que o setup mostrou (ex.: 192.168.0.42)")
                            GuideBullet(text: "Porta VNC: 6080")
                            GuideBullet(text: "Senha VNC: a que você digitou no setup")
                            GuideBullet(text: "Porta do agente: 8765")
                            GuideBullet(text: "Token: o token mostrado no fim do setup")
                            GuideBullet(text: "MAC (opcional): para ligar o PC pela rede")
                        }
                    }

                    GuideStep(number: 4, title: "Fora de casa (opcional)", symbol: "network") {
                        Text("Para acessar fora da Wi-Fi, use Tailscale nos dois aparelhos. O endereço do PC passa a ser o IP 100.x do Tailscale; o resto continua igual.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                        Text("Não abra as portas 6080/8765 no roteador. Prefira a VPN.")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }

                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 12) {
                            trouble("Não conecta na tela", "Confira se o serviço está ativo: systemctl --user status cachyremote-vnc cachyremote-websockify. Veja os logs com journalctl --user -u cachyremote-websockify -n 50.")
                            trouble("Tela preta ou diálogo sumiu", "Reinicie a sessão do TigerVNC: systemctl --user restart cachyremote-vnc. Aprove o diálogo do portal no PC.")
                            trouble("Agente responde 401", "O token do app não bate com ~/.config/cachyremote/agent.json. Rode python3 ~/.local/share/cachyremote/agent.py --print-token e atualize no app.")
                            trouble("Atalhos de app não abrem", "O agente usa gtk-launch e o ID do .desktop. Teste no PC: gtk-launch org.kde.konsole. Para outros apps, edite o atalho no app.")
                            trouble("Firewall", "Libere 6080 e 8765 só para a sua rede local. Com ufw: sudo ufw allow from 192.168.0.0/16 to any port 6080 proto tcp (e o mesmo para 8765).")
                            trouble("Senha VNC", "O VNC clássico usa no máximo 8 caracteres. O setup avisa se você digitar mais.")
                        }
                        .padding(.top, 8)
                    } label: {
                        Label("Problemas comuns", systemImage: "wrench.and.screwdriver")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(16)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Segurança", systemImage: "lock.shield")
                            .font(.subheadline.weight(.semibold))
                        Text("A senha VNC e o token ficam no Keychain do iPhone. O tráfego é ws:// na rede local, protegido pela autenticação VNC. Para fora de casa, use Tailscale ou coloque TLS no websockify. Não exponha o agente na internet.")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.22), lineWidth: 1)
                    )
                }
                .padding(18)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Configurar o PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Três peças")
                .font(.headline)
            Text("O app é o controle. No PC rodam o servidor de tela (TigerVNC), a ponte WebSocket (websockify) e o agente de atalhos. Tudo na sua rede.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func trouble(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold))
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct GuideStep<Content: View>: View {
    let number: Int
    let title: String
    let symbol: String
    let content: Content

    init(number: Int, title: String, symbol: String, @ViewBuilder content: () -> Content) {
        self.number = number
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.accent.opacity(0.14))
                        .frame(width: 30, height: 30)
                    Text("\(number)")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.accent)
                }
                Label(title, systemImage: symbol)
                    .font(.subheadline.weight(.semibold))
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
    }
}

struct GuideBullet: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(Theme.accent)
                .frame(width: 5, height: 5)
                .padding(.top, 6)
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CodeBlock: View {
    let code: String
    @Binding var copied: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(code)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color(red: 0.78, green: 0.86, blue: 0.9))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                UIPasteboard.general.string = code
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
                copied = code
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if copied == code { copied = nil }
                }
            } label: {
                Image(systemName: copied == code ? "checkmark" : "doc.on.doc")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(copied == code ? Theme.accent : Theme.muted)
                    .padding(7)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
    }
}
