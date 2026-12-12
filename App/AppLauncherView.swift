import SwiftUI
import UIKit

struct AppLauncherView: View {
    let host: Host
    let onLaunch: (RemoteApp) -> Void

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var apps: [RemoteApp] = []
    @State private var query = ""
    @State private var loading = true
    @State private var error: String?
    @State private var client: AgentClient?
    @State private var showGuide = false

    private let columns = [GridItem(.adaptive(minimum: 82), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if loading {
                    loadingState
                } else if let error {
                    errorState(error)
                } else {
                    appGrid
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Apps do PC")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar app")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(loading)
                }
            }
            .task { await load() }
            .sheet(isPresented: $showGuide) {
                SetupGuideView()
            }
        }
    }

    // MARK: - States

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text("Lendo os apps do PC…")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 120)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text("Não consegui listar os apps")
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                Button {
                    Task { await load() }
                } label: {
                    Label("Tentar de novo", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    showGuide = true
                } label: {
                    Label("Ver configuração do agente", systemImage: "book")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(24)
    }

    private var appGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(filteredApps.count) apps")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Text("Toque para abrir · segure para fixar")
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)

            if filteredApps.isEmpty {
                ContentUnavailableView.search(text: query)
                    .padding(.top, 40)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(filteredApps) { app in
                        appTile(app)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
        }
    }

    private func appTile(_ app: RemoteApp) -> some View {
        Button {
            onLaunch(app)
            dismiss()
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    RemoteAppIcon(app: app, client: client)
                    if isPinned(app) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .padding(4)
                            .background(Theme.background, in: Circle())
                            .offset(x: 2, y: -2)
                    }
                }
                Text(app.name)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 26, alignment: .top)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                togglePin(app)
            } label: {
                Label(isPinned(app) ? "Remover dos atalhos" : "Fixar nos atalhos",
                      systemImage: isPinned(app) ? "star.slash" : "star")
            }
        }
    }

    // MARK: - Data

    private var filteredApps: [RemoteApp] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(value)
            || ($0.comment?.localizedCaseInsensitiveContains(value) ?? false)
        }
    }

    private func load() async {
        guard let token = Keychain.get(SecretKey.agent(host.id)) else {
            loading = false
            error = "Token do agente não configurado. Edite este PC e cole o token que o setup.sh mostrou."
            return
        }
        guard let client = AgentClient(host: host, token: token) else {
            loading = false
            error = "Endereço do PC inválido."
            return
        }
        self.client = client
        loading = true
        error = nil
        do {
            let result = try await client.apps()
            apps = result
            loading = false
        } catch {
            self.error = error.localizedDescription
            loading = false
        }
    }

    private func isPinned(_ app: RemoteApp) -> Bool {
        store.isPinned(payload: "launch:\(app.id)", kind: .agent, hostID: host.id)
    }

    private func togglePin(_ app: RemoteApp) {
        let payload = "launch:\(app.id)"
        if isPinned(app) {
            store.removeAction(payload: payload, kind: .agent, from: host.id)
        } else {
            store.addAction(
                QuickAction(label: app.name, symbol: "app", kind: .agent, payload: payload),
                to: host.id
            )
        }
        Haptics.tap()
    }
}

struct RemoteAppIcon: View {
    let app: RemoteApp
    let client: AgentClient?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.06))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            } else {
                Image(systemName: "app")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(width: 58, height: 58)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        )
        .task(id: app.id) {
            if let cached = IconCache.shared.image(for: app.id) {
                image = cached
                return
            }
            guard let client else { return }
            if let loaded = await client.icon(id: app.id) {
                IconCache.shared.store(loaded, for: app.id)
                image = loaded
            }
        }
    }
}
