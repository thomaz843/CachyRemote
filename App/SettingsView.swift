import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showGuide = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Qualidade", selection: $store.settings.quality) {
                        Text("Baixa").tag(3)
                        Text("Média").tag(6)
                        Text("Alta").tag(8)
                        Text("Ultra").tag(9)
                    }
                    .onChange(of: store.settings.quality) { _, value in
                        switch value {
                        case 3: store.settings.compression = 7
                        case 6: store.settings.compression = 2
                        case 8: store.settings.compression = 1
                        case 9: store.settings.compression = 0
                        default: break
                        }
                    }

                    Stepper("Compressão: \(store.settings.compression)",
                            value: $store.settings.compression, in: 0...9)

                    Toggle("Escalar para caber", isOn: $store.settings.scaleViewport)
                    Toggle("Somente leitura", isOn: $store.settings.viewOnly)
                    Toggle("Redimensionar sessão remota", isOn: $store.settings.resizeSession)
                } header: {
                    Text("Imagem")
                } footer: {
                    Text("Qualidade alta usa mais banda. Ajuste a sessão remota só se o PC suportar mudar a resolução pela rede.")
                }

                Section {
                    Toggle("Manter tela ligada", isOn: $store.settings.keepAwake)
                    Toggle("Vibração nas teclas", isOn: $store.settings.haptics)
                    Toggle("Reconectar automaticamente", isOn: $store.settings.autoReconnect)
                } header: {
                    Text("Sessão")
                }

                Section {
                    Button {
                        showGuide = true
                    } label: {
                        Label("Configurar o CachyOS", systemImage: "book")
                    }

                    if let url = URL(string: "https://github.com/thomaz843/CachyRemote") {
                        Link(destination: url) {
                            Label("Repositório no GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                } header: {
                    Text("Ajuda")
                }

                Section {
                    HStack {
                        Text("Versão")
                        Spacer()
                        Text(version)
                            .foregroundStyle(Theme.muted)
                    }
                    HStack {
                        Text("Modelo de segurança")
                        Spacer()
                        Text("LAN / VPN")
                            .foregroundStyle(Theme.muted)
                    }
                } header: {
                    Text("Sobre")
                } footer: {
                    Text("Cachy Remote 1.0 · tela ao vivo via TigerVNC + noVNC, atalhos via agente local. Sem telemetria.")
                }

                Section {
                    Text("A senha VNC e o token do agente ficam no Keychain do iPhone. O tráfego é ws:// na rede local; para acesso remoto use Tailscale ou TLS no websockify. Nunca exponha o agente na internet.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                } header: {
                    Text("Segurança")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
            .sheet(isPresented: $showGuide) {
                SetupGuideView()
            }
        }
    }

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

struct ScreenshotPreview: View {
    let payload: ScreenshotPayload
    let onToast: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var shareURL: URL?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: payload.image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .padding(8)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Captura do PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button {
                        UIImageWriteToSavedPhotosAlbum(payload.image, nil, nil, nil)
                        saved = true
                        onToast("Captura salva em Fotos")
                        let generator = UINotificationFeedbackGenerator()
                        generator.notificationOccurred(.success)
                    } label: {
                        Label(saved ? "Salvo em Fotos" : "Salvar em Fotos", systemImage: "photo.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(saved)

                    Button {
                        UIPasteboard.general.image = payload.image
                        onToast("Captura copiada")
                    } label: {
                        Label("Copiar", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
            .onAppear(perform: writeTempFile)
        }
    }

    private func writeTempFile() {
        guard let data = payload.image.pngData() else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cachy-remote-\(Int(Date().timeIntervalSince1970)).png")
        do {
            try data.write(to: url)
            shareURL = url
        } catch {
            print("[CachyRemote] screenshot temp write failed: \(error.localizedDescription)")
        }
    }
}
