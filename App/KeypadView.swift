import SwiftUI

struct KeypadView: View {
    let session: RemoteSession
    let settings: AppSettings
    let onClose: () -> Void

    @State private var latched: Set<Modifier> = []
    @State private var page: Page = .letters

    enum Page: String, CaseIterable, Identifiable {
        case letters = "ABC"
        case numbers = "123"
        case symbols = "#+"

        var id: String { rawValue }
    }

    private let letterRows = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"]
    ]

    private let numberRows = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
        [".", ",", "?", "!", "'", "[", "]", "{", "}", "\\"]
    ]

    private let symbolRows = [
        ["!", "@", "#", "$", "%", "^", "&", "*", "(", ")"],
        ["_", "+", "=", "~", "`", "|", "<", ">", "[", "]"],
        ["{", "}", ";", ":", "'", "\"", ",", ".", "/", "?"]
    ]

    var body: some View {
        VStack(spacing: 8) {
            header

            ScrollView {
                VStack(spacing: 6) {
                    modifierRow
                    pagePicker
                    specialRow
                    keyRows
                    spaceRow
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxHeight: 430)
        .background(.ultraThinMaterial)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
        .overlay(
            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 20, y: -4)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(Color.white.opacity(0.22))
                .frame(width: 38, height: 5)

            HStack(spacing: 10) {
                Label("Teclado", systemImage: "keyboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                if !latched.isEmpty {
                    Text(latched.map(\.label).joined(separator: " + "))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.black.opacity(0.8))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.accent, in: Capsule())
                }

                Spacer()

                Button {
                    release()
                } label: {
                    Text("Soltar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)

                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar teclado")
            }
            .padding(.horizontal, 14)
        }
    }

    // MARK: - Modifiers

    private var modifierRow: some View {
        HStack(spacing: 5) {
            ForEach(Modifier.allCases) { modifier in
                Button {
                    if latched.contains(modifier) {
                        latched.remove(modifier)
                    } else {
                        latched.insert(modifier)
                    }
                    Haptics.tap(settings.haptics)
                } label: {
                    Text(modifier.label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(latched.contains(modifier) ? .black.opacity(0.85) : .white.opacity(0.9))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(
                            latched.contains(modifier) ? Theme.accent : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                latched.removeAll()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 38, height: 36)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Limpar modificadores")
        }
    }

    private var pagePicker: some View {
        Picker("Página", selection: $page) {
            ForEach(Page.allCases) { page in
                Text(page.rawValue).tag(page)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
    }

    // MARK: - Keys

    private var specialRow: some View {
        HStack(spacing: 5) {
            key("esc", label: "Esc", width: nil)
            key("tab", label: "Tab", width: nil)
            key("backspace", label: "⌫", width: nil)
            key("enter", label: "⏎", width: nil)
            key("left", label: "←", width: nil)
            key("up", label: "↑", width: nil)
            key("down", label: "↓", width: nil)
            key("right", label: "→", width: nil)
        }
    }

    @ViewBuilder
    private var keyRows: some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
            HStack(spacing: 5) {
                ForEach(row, id: \.self) { token in
                    key(token, label: token, width: nil)
                }
                if index == 2 && page == .letters {
                    key("backspace", label: "⌫", width: 52)
                }
            }
        }
    }

    private var rows: [[String]] {
        switch page {
        case .letters: return letterRows
        case .numbers: return numberRows
        case .symbols: return symbolRows
        }
    }

    private var spaceRow: some View {
        HStack(spacing: 5) {
            key("home", label: "Home", width: 62)
            key("end", label: "End", width: 56)
            key("pageup", label: "PgUp", width: 56)
            key("pagedown", label: "PgDn", width: 56)
            Button {
                send("space")
            } label: {
                Text("espaço")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func key(_ token: String, label: String, width: CGFloat?) -> some View {
        Button {
            send(token)
        } label: {
            Text(label)
                .font(.system(size: token.count == 1 ? 17 : 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: width == nil ? .infinity : nil, minHeight: 38)
                .frame(width: width)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.04), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sending

    private func send(_ token: String) {
        guard let key = KeyCatalog.def(for: token) else { return }
        let modifiers = Modifier.allCases.filter { latched.contains($0) }
        session.sendCombo(modifiers: modifiers, key: key)
        if !latched.isEmpty { latched.removeAll() }
        Haptics.tap(settings.haptics)
    }

    private func release() {
        session.releaseAll()
        latched.removeAll()
        Haptics.tap(settings.haptics)
    }
}
