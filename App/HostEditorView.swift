import SwiftUI

struct HostEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Host
    @State private var isNew: Bool
    @State private var vncPassword = ""
    @State private var agentToken = ""
    @State private var secretsLoaded = false
    @State private var revealVNC = false
    @State private var revealToken = false
    @State private var testState: TestState = .idle
    @State private var showGuide = false
    @State private var editingAction: QuickAction?
    @State private var editingActionIsNew = false
    @State private var confirmDelete = false

    enum TestState: Equatable {
        case idle
        case running
        case success(String)
        case failure(String)
    }

    init(host: Host, isNew: Bool) {
        _draft = State(initialValue: host)
        _isNew = State(initialValue: isNew)
    }

    var body: some View {
        NavigationStack {
            Form {
                connectionSection
                agentSection
                wakeSection
                actionsSection

                if !isNew {
                    Section {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("Excluir este PC", systemImage: "trash")
                        }
                    }
                }

                Section {
                    Button {
                        showGuide = true
                    } label: {
                        Label("Abrir guia de configuração", systemImage: "book")
                    }
                } footer: {
                    Text("Versão 1.0 · Cachy Remote")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(isNew ? "Novo PC" : "Editar PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { save() }
                        .fontWeight(.semibold)
                        .disabled(draft.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
            }
            .sheet(isPresented: $showGuide) {
                SetupGuideView()
            }
            .sheet(item: $editingAction) { action in
                QuickActionEditor(action: action, isNew: editingActionIsNew) { saved in
                    if let index = draft.quickActions.firstIndex(where: { $0.id == saved.id }) {
                        draft.quickActions[index] = saved
                    } else {
                        draft.quickActions.append(saved)
                    }
                }
            }
            .alert("Excluir PC?", isPresented: $confirmDelete) {
                Button("Excluir", role: .destructive) {
                    store.delete(draft)
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O PC continua intacto. Só este cadastro sai do iPhone.")
            }
            .onAppear(perform: loadSecrets)
        }
    }

    // MARK: - Sections

    private var connectionSection: some View {
        Section {
            TextField("Nome (ex.: Meu CachyOS)", text: $draft.name)

            TextField("IP ou hostname (ex.: 192.168.0.42)", text: $draft.address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            HStack {
                Text("Porta VNC")
                Spacer()
                TextField("6080", value: $draft.wsPort, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
            }

            TextField("Caminho WebSocket", text: $draft.wsPath)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Toggle("Usar wss:// (TLS)", isOn: $draft.useTLS)

            HStack {
                Group {
                    if revealVNC {
                        TextField("Senha VNC", text: $vncPassword)
                    } else {
                        SecureField("Senha VNC", text: $vncPassword)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    revealVNC.toggle()
                } label: {
                    Image(systemName: revealVNC ? "eye.slash" : "eye")
                        .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Conexão")
        } footer: {
            Text("A senha VNC clássica tem no máximo 8 caracteres. Ela fica no Keychain do iPhone.")
        }
    }

    private var agentSection: some View {
        Section {
            HStack {
                Text("Porta do agente")
                Spacer()
                TextField("8765", value: $draft.agentPort, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
            }

            HStack {
                Group {
                    if revealToken {
                        TextField("Token do agente", text: $agentToken)
                    } else {
                        SecureField("Token do agente", text: $agentToken)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    revealToken.toggle()
                } label: {
                    Image(systemName: revealToken ? "eye.slash" : "eye")
                        .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
            }

            Button {
                testAgent()
            } label: {
                HStack(spacing: 8) {
                    if testState == .running {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "bolt.horizontal.circle")
                    }
                    Text("Testar agente")
                }
            }
            .disabled(testState == .running || draft.address.isEmpty || agentToken.isEmpty)

            switch testState {
            case .success(let message):
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
            case .failure(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            default:
                EmptyView()
            }
        } header: {
            Text("Agente de atalhos")
        } footer: {
            Text("O agente executa atalhos como abrir apps, travar, capturar tela e volume. Sem ele, a tela ao vivo e o teclado continuam funcionando.")
        }
    }

    private var wakeSection: some View {
        Section {
            TextField("MAC (AA:BB:CC:DD:EE:FF)", text: $draft.mac)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()

            Button {
                let ok = WakeOnLAN.wake(mac: draft.mac)
                testState = ok ? .success("Pacote mágico enviado") : .failure("MAC inválido")
            } label: {
                Label("Enviar pacote mágico", systemImage: "power.circle")
            }
            .disabled(!draft.hasMAC)
        } header: {
            Text("Wake-on-LAN")
        } footer: {
            Text("Para ligar o PC pela rede, ative WoWLAN na BIOS/placa e mantenha o cabo ou Wi-Fi ligado. Funciona na mesma rede local.")
        }
    }

    private var actionsSection: some View {
        Section {
            ForEach(draft.quickActions) { action in
                Button {
                    editingAction = action
                    editingActionIsNew = false
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: action.symbol)
                            .frame(width: 24)
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.label)
                                .foregroundStyle(.primary)
                            Text("\(action.kind.label) · \(action.payload)")
                                .font(.caption2)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        if action.confirm {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(action.destructive ? .red : .orange)
                        }
                    }
                }
            }
            .onDelete { offsets in
                draft.quickActions.remove(atOffsets: offsets)
            }
            .onMove { source, destination in
                draft.quickActions.move(fromOffsets: source, toOffset: destination)
            }

            Button {
                editingAction = QuickAction(label: "", symbol: "bolt.fill", kind: .agent, payload: "")
                editingActionIsNew = true
            } label: {
                Label("Adicionar atalho", systemImage: "plus.circle")
            }

            Button {
                draft.quickActions = Host.defaultActions
            } label: {
                Label("Restaurar atalhos padrão", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("Atalhos rápidos")
        } footer: {
            Text("Aparecem no botão ⚡ durante a sessão. Use Editar para reordenar ou remover.")
        }
    }

    // MARK: - Actions

    private func loadSecrets() {
        guard !secretsLoaded else { return }
        secretsLoaded = true
        if !isNew {
            vncPassword = Keychain.get(SecretKey.vnc(draft.id)) ?? ""
            agentToken = Keychain.get(SecretKey.agent(draft.id)) ?? ""
        }
    }

    private func save() {
        var value = draft
        value.address = value.address.trimmingCharacters(in: .whitespacesAndNewlines)
        value.wsPath = value.wsPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.wsPath.isEmpty { value.wsPath = "/websockify" }
        if !value.wsPath.hasPrefix("/") { value.wsPath = "/" + value.wsPath }
        value.wsPort = min(max(value.wsPort, 1), 65535)
        value.agentPort = min(max(value.agentPort, 1), 65535)
        value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.name.isEmpty { value.name = value.address }

        store.upsert(value)

        if vncPassword.isEmpty {
            Keychain.delete(SecretKey.vnc(value.id))
        } else {
            Keychain.set(vncPassword, account: SecretKey.vnc(value.id))
        }
        if agentToken.isEmpty {
            Keychain.delete(SecretKey.agent(value.id))
        } else {
            Keychain.set(agentToken, account: SecretKey.agent(value.id))
        }

        Haptics.success(store.settings.haptics)
        dismiss()
    }

    private func testAgent() {
        guard let client = AgentClient(host: draft, token: agentToken) else {
            testState = .failure("Preencha endereço e token.")
            return
        }
        testState = .running
        Task { @MainActor in
            do {
                let health = try await client.health()
                let name = health.hostname ?? "PC"
                testState = .success("Conectado a \(name)")
            } catch {
                testState = .failure(error.localizedDescription)
            }
        }
    }
}

// MARK: - Quick action editor

struct QuickActionEditor: View {
    @Environment(\.dismiss) private var dismiss

    @State private var action: QuickAction
    private let isNew: Bool
    private let onSave: (QuickAction) -> Void

    private let symbols = [
        "bolt.fill", "lock.fill", "terminal.fill", "folder.fill", "safari.fill",
        "camera.viewfinder", "rectangle.on.rectangle", "square.grid.2x2",
        "playpause.fill", "speaker.slash.fill", "arrow.clockwise", "power",
        "display", "keyboard", "text.cursor", "app", "globe", "music.note",
        "video.fill", "printer.fill", "moon.fill", "sun.max.fill", "wifi",
        "externaldrive.fill", "doc.text.fill", "scissors", "clipboard", "arrow.up.right"
    ]

    init(action: QuickAction, isNew: Bool, onSave: @escaping (QuickAction) -> Void) {
        _action = State(initialValue: action)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome do atalho", text: $action.label)

                    Picker("Tipo", selection: $action.kind) {
                        ForEach(QuickAction.Kind.allCases) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 6) {
                        TextField(payloadPlaceholder, text: $action.payload, axis: .vertical)
                            .lineLimit(1...4)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text(payloadHint)
                            .font(.caption2)
                            .foregroundStyle(Theme.muted)
                    }
                } header: {
                    Text("Ação")
                }

                Section {
                    Toggle("Pedir confirmação", isOn: $action.confirm)
                    Toggle("Marcar como destrutiva", isOn: $action.destructive)
                } footer: {
                    Text("Use confirmação em desligar, reiniciar ou comandos que mudam o PC.")
                }

                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                        ForEach(symbols, id: \.self) { symbol in
                            Button {
                                action.symbol = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 17))
                                    .frame(width: 38, height: 38)
                                    .foregroundStyle(action.symbol == symbol ? .black : Theme.accent)
                                    .background(
                                        action.symbol == symbol ? Theme.accent : Theme.accent.opacity(0.1),
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Ícone")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(isNew ? "Novo atalho" : "Editar atalho")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        var value = action
                        value.label = value.label.trimmingCharacters(in: .whitespacesAndNewlines)
                        if value.label.isEmpty {
                            value.label = value.payload
                        }
                        onSave(value)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(action.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || action.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var payloadPlaceholder: String {
        switch action.kind {
        case .agent: return "lock, launch:org.kde.konsole, screenshot, reboot…"
        case .keys: return "super+d, ctrl+alt+t, alt+tab, F5…"
        case .text: return "Texto que será digitado no PC"
        }
    }

    private var payloadHint: String {
        switch action.kind {
        case .agent:
            return "Ações do agente: lock, logout, suspend, reboot, shutdown, screenshot, volume_up, volume_down, mute, media_play_pause, media_next, media_prev, launch:<id-do-.desktop>, open:<url>, notify:<texto>. Com allow_exec ligado: exec:<comando>."
        case .keys:
            return "Combinação separada por +. Teclas: super, ctrl, alt, shift, esc, tab, enter, backspace, delete, setas, home, end, pageup, pagedown, f1–f12."
        case .text:
            return "O app envia o texto caractere por caractere para a janela ativa do PC."
        }
    }
}
