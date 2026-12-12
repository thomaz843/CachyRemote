import SwiftUI

struct QuickActionsView: View {
    let host: Host
    let agentOnline: Bool?
    let onRun: (QuickAction) -> Void
    let onOpenApps: () -> Void
    let onPaste: () -> Void
    let onWake: () -> Void
    let onReconnect: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pending: QuickAction?

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusRow
                    utilityRow

                    Text("Atalhos do PC")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.muted)

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(host.quickActions) { action in
                            tile(action)
                        }
                    }

                    if host.quickActions.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.slash")
                                .font(.title2)
                                .foregroundStyle(Theme.muted)
                            Text("Nenhum atalho configurado")
                                .font(.footnote.weight(.semibold))
                            Text("Edite o PC para adicionar atalhos ou use o launcher de apps.")
                                .font(.caption)
                                .foregroundStyle(Theme.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                    }
                }
                .padding(18)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Atalhos rápidos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
            .alert("Confirmar ação", isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ), presenting: pending) { action in
                Button("Cancelar", role: .cancel) { pending = nil }
                Button(action.label, role: action.destructive ? .destructive : nil) {
                    execute(action)
                }
            } message: { action in
                Text("Executar “\(action.label)” no PC agora?")
            }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(agentOnline == true ? Theme.accent : (agentOnline == false ? .orange : .gray))
                .frame(width: 7, height: 7)
            Text(agentOnline == true ? "Agente online" : (agentOnline == false ? "Agente offline" : "Agente não verificado"))
                .font(.caption)
                .foregroundStyle(Theme.muted)
            Spacer()
            Text(host.name.isEmpty ? host.displayAddress : host.name)
                .font(.caption2)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
    }

    private var utilityRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                utility("Apps", "square.grid.2x2", tint: Theme.accent) {
                    dismiss()
                    afterDismiss { onOpenApps() }
                }
                utility("Colar", "doc.on.clipboard", tint: Theme.accent) {
                    dismiss()
                    afterDismiss { onPaste() }
                }
                utility("Acordar", "power", tint: .orange) {
                    dismiss()
                    afterDismiss { onWake() }
                }
                utility("Reconectar", "arrow.clockwise", tint: Theme.muted) {
                    dismiss()
                    afterDismiss { onReconnect() }
                }
            }
        }
    }

    private func utility(_ title: String, _ symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(tint.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func tile(_ action: QuickAction) -> some View {
        Button {
            Haptics.tap()
            if action.confirm {
                pending = action
            } else {
                execute(action)
            }
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: action.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(action.destructive ? .red : Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(
                        (action.destructive ? Color.red : Theme.accent).opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                Spacer(minLength: 0)

                Text(action.label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(action.kind.label)
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .padding(11)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                pending = action
            } label: {
                Label("Executar…", systemImage: "play")
            }
        }
    }

    private func execute(_ action: QuickAction) {
        pending = nil
        dismiss()
        afterDismiss { onRun(action) }
    }

    private func afterDismiss(_ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            work()
        }
    }
}
