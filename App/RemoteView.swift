import SwiftUI
import UIKit

struct RemoteView: View {
    let hostID: UUID
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var session = RemoteSession()
    @State private var showKeypad = false
    @State private var showText = false
    @State private var showActions = false
    @State private var showApps = false
    @State private var showSettings = false
    @State private var showGuide = false
    @State private var chromeVisible = true
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var agentOnline: Bool?
    @State private var screenshot: ScreenshotPayload?

    private var host: Host? { store.host(id: hostID) }

    var body: some View {
        Group {
            if let host {
                remote(host)
            } else {
                missingHost
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }

    // MARK: - Main layout

    private func remote(_ host: Host) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()

            NoVNCWebView(session: session)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if chromeVisible {
                    topBar(host)
                } else {
                    HStack {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { chromeVisible = true }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(8)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 14)
                        .padding(.top, 6)
                        Spacer()
                    }
                }

                if case .failed(let message) = session.state {
                    failureBanner(message)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()
            }

            if chromeVisible {
                VStack {
                    Spacer()
                    bottomBar(host)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        Haptics.tap(store.settings.haptics)
                        showActions = true
                    } label: {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.85))
                            .frame(width: 52, height: 52)
                            .background(Theme.accent, in: Circle())
                            .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Atalhos rápidos")
                    .padding(.trailing, 20)
                    .padding(.bottom, chromeVisible ? 94 : 24)
                }
            }

            if showKeypad {
                VStack(spacing: 0) {
                    Spacer()
                    KeypadView(session: session,
                               settings: store.settings,
                               onClose: { withAnimation(.easeOut(duration: 0.2)) { showKeypad = false } })
                        .transition(.move(edge: .bottom))
                }
                .ignoresSafeArea(edges: .bottom)
                .zIndex(10)
            }

            if let toast {
                VStack {
                    Spacer()
                    ToastView(text: toast)
                        .padding(.bottom, showKeypad ? 380 : 110)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .zIndex(20)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
        .onAppear { connect(host) }
        .onDisappear {
            session.disconnect()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                if store.settings.keepAwake {
                    UIApplication.shared.isIdleTimerDisabled = true
                }
                if !session.state.isConnected && !session.state.isConnecting {
                    session.reconnect()
                }
            } else {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        .onChange(of: store.settings) { _, newValue in
            session.setViewOnly(newValue.viewOnly)
            session.setQuality(newValue.quality, compression: newValue.compression)
            session.setScale(newValue.scaleViewport)
        }
        .onChange(of: session.clipboardPayload) { _, payload in
            if payload != nil {
                showToast("Clipboard recebido do PC")
            }
        }
        .sheet(isPresented: $showText) {
            TextInputView(session: session)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showActions) {
            QuickActionsView(
                host: host,
                agentOnline: agentOnline,
                onRun: { action in run(action, host: host) },
                onOpenApps: { showApps = true },
                onPaste: { pasteFromPhone() },
                onWake: { wake(host) },
                onReconnect: { session.reconnect() }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showApps) {
            AppLauncherView(host: host,
                            onLaunch: { app in launch(app, host: host) })
                .environmentObject(store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showGuide) {
            SetupGuideView()
        }
        .sheet(item: $screenshot) { payload in
            ScreenshotPreview(payload: payload, onToast: { showToast($0) })
        }
    }

    // MARK: - Top bar

    private func topBar(_ host: Host) -> some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Voltar")

            VStack(alignment: .leading, spacing: 2) {
                Text(host.name.isEmpty ? host.displayAddress : host.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                    Text(session.state.label)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)

                    if let agentOnline {
                        Text("·")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.35))
                        Image(systemName: agentOnline ? "bolt.horizontal.circle.fill" : "bolt.horizontal.circle")
                            .font(.caption2)
                            .foregroundStyle(agentOnline ? Theme.accent : .orange)
                    }
                }
            }

            Spacer(minLength: 4)

            Button {
                store.settings.viewOnly.toggle()
                session.setViewOnly(store.settings.viewOnly)
                showToast(store.settings.viewOnly ? "Somente leitura" : "Controle ativado")
            } label: {
                Image(systemName: store.settings.viewOnly ? "eye.slash.fill" : "eye")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(store.settings.viewOnly ? Color.orange : Color.white)
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.settings.viewOnly ? "Ativar controle" : "Somente leitura")

            Menu {
                qualityMenu
                Divider()
                Button {
                    session.reconnect()
                } label: {
                    Label("Reconectar", systemImage: "arrow.clockwise")
                }
                Button {
                    session.releaseAll()
                } label: {
                    Label("Soltar teclas", systemImage: "keyboard.badge.ellipsis")
                }
                Button {
                    session.ctrlAltDel()
                } label: {
                    Label("Ctrl+Alt+Del", systemImage: "power")
                }
                Divider()
                Button {
                    withAnimation { chromeVisible = false }
                } label: {
                    Label("Esconder controles", systemImage: "rectangle.compress.vertical")
                }
                Button {
                    showSettings = true
                } label: {
                    Label("Ajustes", systemImage: "gearshape")
                }
                Button {
                    showGuide = true
                } label: {
                    Label("Como configurar", systemImage: "book")
                }
                Divider()
                Button(role: .destructive) {
                    session.disconnect()
                    dismiss()
                } label: {
                    Label("Desconectar", systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(
            LinearGradient(colors: [.black.opacity(0.72), .black.opacity(0.28), .clear],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private var qualityMenu: some View {
        Menu {
            qualityButton("Baixa", quality: 3, compression: 7)
            qualityButton("Média", quality: 6, compression: 2)
            qualityButton("Alta", quality: 8, compression: 1)
            qualityButton("Ultra", quality: 9, compression: 0)
            Divider()
            Button {
                store.settings.scaleViewport.toggle()
                session.setScale(store.settings.scaleViewport)
            } label: {
                Label(store.settings.scaleViewport ? "Escala automática ✓" : "Escala automática",
                      systemImage: "arrow.up.left.and.arrow.down.right")
            }
        } label: {
            Label("Qualidade: \(store.settings.qualityLabel)", systemImage: "slider.horizontal.3")
        }
    }

    private func qualityButton(_ title: String, quality: Int, compression: Int) -> some View {
        Button {
            store.settings.quality = quality
            store.settings.compression = compression
            session.setQuality(quality, compression: compression)
        } label: {
            if store.settings.quality == quality {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    // MARK: - Bottom bar

    private func bottomBar(_ host: Host) -> some View {
        HStack(spacing: 4) {
            barButton("Teclado", "keyboard") {
                withAnimation(.easeOut(duration: 0.2)) { showKeypad.toggle() }
            }
            barButton("Texto", "text.cursor") { showText = true }
            barButton("Apps", "square.grid.2x2") { showApps = true }
            barButton("Atalhos", "bolt.horizontal") { showActions = true }
            barButton("Mais", "ellipsis.circle") { showSettings = true }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func barButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap(store.settings.haptics)
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.9))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Banners

    private func failureBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sem conexão")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            Button("Tentar") {
                session.reconnect()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.accent)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    // MARK: - Actions

    private func connect(_ host: Host) {
        session.autoReconnect = store.settings.autoReconnect
        session.connect(config: config(for: host))
        store.touch(host.id)
        checkAgent(host)
        if store.settings.keepAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    private func config(for host: Host) -> RemoteSession.ConnectConfig {
        RemoteSession.ConnectConfig(
            url: host.webSocketURL?.absoluteString ?? "",
            password: Keychain.get(SecretKey.vnc(host.id)) ?? "",
            viewOnly: store.settings.viewOnly,
            quality: store.settings.quality,
            compression: store.settings.compression,
            scale: store.settings.scaleViewport,
            resize: store.settings.resizeSession
        )
    }

    private func run(_ action: QuickAction, host: Host) {
        switch action.kind {
        case .keys:
            session.sendShortcut(action.payload)
            Haptics.tap(store.settings.haptics)
            showToast("\(action.label) enviado")

        case .text:
            session.typeText(action.payload)
            Haptics.tap(store.settings.haptics)
            showToast("Texto enviado")

        case .agent:
            let spec = AgentActionSpec.parse(action.payload)
            guard let token = Keychain.get(SecretKey.agent(host.id)),
                  let client = AgentClient(host: host, token: token) else {
                showToast("Configure o token do agente neste PC")
                Haptics.error(store.settings.haptics)
                return
            }
            Task { @MainActor in
                do {
                    let result = try await client.run(action: spec.action, arg: spec.arg)
                    agentOnline = true
                    if spec.action == "screenshot", let path = result.path {
                        await loadScreenshot(client, path: path)
                    }
                    showToast(result.message ?? "Feito")
                    Haptics.success(store.settings.haptics)
                } catch {
                    agentOnline = false
                    showToast(error.localizedDescription)
                    Haptics.error(store.settings.haptics)
                }
            }
        }
    }

    private func launch(_ app: RemoteApp, host: Host) {
        guard let token = Keychain.get(SecretKey.agent(host.id)),
              let client = AgentClient(host: host, token: token) else {
            showToast("Configure o token do agente")
            return
        }
        Task { @MainActor in
            do {
                let result = try await client.run(action: "launch", arg: app.id)
                agentOnline = true
                showToast(result.message ?? "Abrindo \(app.name)")
                Haptics.success(store.settings.haptics)
            } catch {
                agentOnline = false
                showToast(error.localizedDescription)
                Haptics.error(store.settings.haptics)
            }
        }
    }

    private func loadScreenshot(_ client: AgentClient, path: String) async {
        do {
            let data = try await client.fetchFile(path: path)
            guard let image = UIImage(data: data) else {
                showToast("O arquivo não é uma imagem")
                return
            }
            screenshot = ScreenshotPayload(image: image, path: path)
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func pasteFromPhone() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            showToast("Clipboard do iPhone está vazio")
            return
        }
        session.pasteRemote(text)
        Haptics.tap(store.settings.haptics)
        showToast("Colado no PC")
    }

    private func wake(_ host: Host) {
        let ok = WakeOnLAN.wake(mac: host.mac)
        showToast(ok ? "Pacote mágico enviado" : "MAC inválido")
        if ok { Haptics.success(store.settings.haptics) }
    }

    private func checkAgent(_ host: Host) {
        guard let token = Keychain.get(SecretKey.agent(host.id)),
              let client = AgentClient(host: host, token: token) else {
            agentOnline = nil
            return
        }
        Task { @MainActor in
            do {
                _ = try await client.health()
                agentOnline = true
            } catch {
                agentOnline = false
            }
        }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) { toast = nil }
        }
    }

    private var statusColor: Color {
        switch session.state {
        case .connected: return Theme.accent
        case .connecting: return .yellow
        case .failed: return .red
        case .disconnected: return .gray
        case .idle: return .gray
        }
    }

    private var missingHost: some View {
        VStack(spacing: 14) {
            Image(systemName: "display.trianglebadge.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(Theme.muted)
            Text("PC não encontrado")
                .font(.headline)
            Button("Voltar") { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }
}

struct ScreenshotPayload: Identifiable {
    let id = UUID()
    let image: UIImage
    let path: String
}
