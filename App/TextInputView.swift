import SwiftUI
import UIKit

struct TextInputView: View {
    let session: RemoteSession
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var live = false
    @State private var lastSent = ""
    @State private var status: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "text.cursor")
                        .foregroundStyle(Theme.accent)
                    Text("Digite aqui e envie para a janela ativa do PC.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    Spacer()
                }

                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.stroke, lineWidth: 1)
                    )
                    .frame(minHeight: 180)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: text) { _, newValue in
                        guard live else { return }
                        sendDiff(to: newValue)
                    }

                HStack(spacing: 8) {
                    Toggle(isOn: $live) {
                        Label("Enviar ao digitar", systemImage: "bolt.horizontal")
                            .font(.footnote.weight(.medium))
                    }
                    .toggleStyle(.switch)
                    .onChange(of: live) { _, isOn in
                        if isOn {
                            lastSent = ""
                            sendDiff(to: text)
                        }
                    }
                }
                .padding(.horizontal, 2)

                if let status {
                    Label(status, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            session.typeText(text)
                            show("Texto digitado no PC")
                        } label: {
                            Label("Digitar", systemImage: "paperplane.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(text.isEmpty)

                        Button {
                            session.typeText(text + "\n")
                            show("Texto enviado com Enter")
                        } label: {
                            Label("+ Enter", systemImage: "return")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(text.isEmpty)
                    }

                    HStack(spacing: 8) {
                        Button {
                            session.pasteRemote(text)
                            show("Colado no PC (Ctrl+V)")
                        } label: {
                            Label("Colar no PC", systemImage: "doc.on.clipboard")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(text.isEmpty)

                        Button {
                            session.setClipboard(text)
                            show("Texto enviado para a área de transferência do PC")
                        } label: {
                            Label("Só copiar", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(text.isEmpty)
                    }

                    HStack(spacing: 8) {
                        Button {
                            if let clipboard = UIPasteboard.general.string {
                                text = clipboard
                            }
                        } label: {
                            Label("Colar do iPhone", systemImage: "arrow.down.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())

                        Button {
                            session.sendCombo(modifiers: [.ctrl], keysym: 0x76, code: "KeyV")
                            show("Ctrl+V enviado")
                        } label: {
                            Label("Ctrl+V", systemImage: "command")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .font(.footnote.weight(.semibold))
            }
            .padding(18)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Enviar texto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Limpar") {
                        text = ""
                        lastSent = ""
                    }
                }
            }
            .onAppear {
                focused = true
            }
        }
    }

    private func show(_ message: String) {
        withAnimation { status = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { status = nil }
        }
    }

    private func sendDiff(to newValue: String) {
        let old = Array(lastSent)
        let new = Array(newValue)
        var prefix = 0
        while prefix < min(old.count, new.count) && old[prefix] == new[prefix] {
            prefix += 1
        }
        let deletions = old.count - prefix
        if deletions > 0 {
            for _ in 0..<deletions {
                session.sendKey(0xff08, code: "Backspace", down: true)
                session.sendKey(0xff08, code: "Backspace", down: false)
            }
        }
        if prefix < new.count {
            session.typeText(String(new[prefix...]))
        }
        lastSent = newValue
    }
}
