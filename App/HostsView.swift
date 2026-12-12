import SwiftUI

struct HostDraft: Identifiable {
    let id = UUID()
    var host: Host
    let isNew: Bool
}

struct HostsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var draft: HostDraft?
    @State private var showGuide = false
    @State private var showSettings = false
    @State private var deleting: Host?
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        header

                        if store.hosts.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(store.hosts) { host in
                                    NavigationLink(value: host.id) {
                                        HostCard(host: host)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            draft = HostDraft(host: host, isNew: false)
                                        } label: {
                                            Label("Editar", systemImage: "slider.horizontal.3")
                                        }

                                        if host.hasMAC {
                                            Button {
                                                wake(host)
                                            } label: {
                                                Label("Acordar (Wake-on-LAN)", systemImage: "power.circle")
                                            }
                                        }

                                        Button {
                                            duplicate(host)
                                        } label: {
                                            Label("Duplicar", systemImage: "plus.square.on.square")
                                        }

                                        Divider()

                                        Button(role: .destructive) {
                                            deleting = host
                                        } label: {
                                            Label("Excluir", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }

                        footer
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Cachy Remote")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showGuide = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .accessibilityLabel("Como configurar")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Ajustes")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        addHost()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Adicionar PC")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                RemoteView(hostID: id)
            }
            .sheet(item: $draft) { value in
                HostEditorView(host: value.host, isNew: value.isNew)
                    .environmentObject(store)
            }
            .sheet(isPresented: $showGuide) {
                SetupGuideView()
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(store)
            }
            .alert("Excluir PC?", isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { host in
                Button("Excluir", role: .destructive) {
                    store.delete(host)
                }
                Button("Cancelar", role: .cancel) {}
            } message: { host in
                Text("\(host.name.isEmpty ? host.displayAddress : host.name) será removido deste iPhone. Nada muda no PC.")
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    ToastView(text: toast)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.accent.opacity(0.9), Color(red: 0.25, green: 0.5, blue: 0.95)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                Image(systemName: "display.and.arrow.down")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.82))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Seu CachyOS na mão")
                    .font(.headline)
                Text("Tela ao vivo, teclado, mouse e atalhos pelo iPhone.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.1))
                    .frame(width: 104, height: 104)
                Image(systemName: "display")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(Theme.accent)
            }

            VStack(spacing: 8) {
                Text("Nenhum PC conectado")
                    .font(.title3.weight(.semibold))
                Text("Rode o agente no CachyOS, deixe o iPhone na mesma rede e adicione o endereço do PC.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 10) {
                Button {
                    addHost()
                } label: {
                    Label("Adicionar PC", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    showGuide = true
                } label: {
                    Label("Como configurar o PC", systemImage: "terminal")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 8)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
            Text("Tudo fica entre o iPhone e o seu PC. Senhas e token vão para o Keychain do iOS.")
        }
        .font(.caption2)
        .foregroundStyle(Theme.muted)
        .multilineTextAlignment(.center)
        .padding(.top, 6)
    }

    // MARK: - Actions

    private func addHost() {
        var host = Host()
        host.name = ""
        draft = HostDraft(host: host, isNew: true)
    }

    private func duplicate(_ host: Host) {
        var copy = host
        copy.id = UUID()
        copy.name = host.name.isEmpty ? "Cópia" : "\(host.name) (cópia)"
        copy.createdAt = Date()
        copy.lastConnected = nil
        draft = HostDraft(host: copy, isNew: true)
    }

    private func wake(_ host: Host) {
        let ok = WakeOnLAN.wake(mac: host.mac)
        withAnimation { toast = ok ? "Pacote mágico enviado" : "MAC inválido" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toast = nil }
        }
    }
}

struct HostCard: View {
    let host: Host

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.accent.opacity(0.12))
                    .frame(width: 46, height: 46)
                Image(systemName: "display")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(host.name.isEmpty ? host.displayAddress : host.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(host.displayAddress)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    MiniChip(text: "\(host.quickActions.count) atalhos", symbol: "bolt.fill")
                    if host.hasMAC {
                        MiniChip(text: "WoL", symbol: "power")
                    }
                    if let last = host.lastConnected {
                        MiniChip(text: last.formatted(date: .abbreviated, time: .shortened), symbol: "clock")
                    }
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct MiniChip: View {
    let text: String
    let symbol: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.white.opacity(0.05), in: Capsule())
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.footnote.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.black.opacity(0.86))
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0.07),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
    }
}
