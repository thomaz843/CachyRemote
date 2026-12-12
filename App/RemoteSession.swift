import Foundation
import WebKit
import UIKit

struct ClipboardPayload: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

final class RemoteSession: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case connecting
        case connected
        case disconnected
        case failed(String)

        var label: String {
            switch self {
            case .idle: return "Pronto"
            case .connecting: return "Conectando…"
            case .connected: return "Ao vivo"
            case .disconnected: return "Desconectado"
            case .failed(let message): return message
            }
        }

        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }

        var isConnecting: Bool {
            if case .connecting = self { return true }
            return false
        }
    }

    struct ConnectConfig {
        let url: String
        let password: String
        let viewOnly: Bool
        let quality: Int
        let compression: Int
        let scale: Bool
        let resize: Bool
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var webReady = false
    @Published var clipboardPayload: ClipboardPayload?
    @Published var bellCount = 0

    weak var webView: WKWebView?

    private var config: ConnectConfig?
    private var reconnectAttempts = 0
    private var reconnectTask: Task<Void, Never>?
    private var wasConnected = false
    var autoReconnect = true

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    // MARK: - Connection

    func connect(config: ConnectConfig) {
        self.config = config
        reconnectAttempts = 0
        wasConnected = false
        state = .idle
        if webReady {
            sendConnect(config)
        }
    }

    func reconnect() {
        guard let config else { return }
        reconnectAttempts = 0
        sendConnect(config)
    }

    func disconnect() {
        reconnectTask?.cancel()
        config = nil
        eval("CR.disconnect()")
        state = .disconnected
        wasConnected = false
    }

    private func sendConnect(_ config: ConnectConfig) {
        reconnectTask?.cancel()
        let dictionary: [String: Any] = [
            "url": config.url,
            "password": config.password,
            "viewOnly": config.viewOnly,
            "quality": config.quality,
            "compression": config.compression,
            "scale": config.scale,
            "resize": config.resize
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dictionary),
              let json = String(data: data, encoding: .utf8) else { return }
        state = .connecting
        eval("CR.connect(\(json))")
    }

    private func scheduleReconnect() {
        guard autoReconnect, let config, reconnectAttempts < 3 else { return }
        reconnectAttempts += 1
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                self.sendConnect(config)
            }
        }
    }

    // MARK: - Input

    func sendKey(_ keysym: UInt32, code: String, down: Bool) {
        eval("CR.sendKey(\(keysym), \"\(code)\", \(down ? "true" : "false"))")
    }

    func sendCombo(modifiers: [Modifier], keysym: UInt32, code: String) {
        let mods = modifiers.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        eval("CR.combo([\(mods)], \(keysym), \"\(code)\")")
    }

    func sendCombo(modifiers: [Modifier], key: KeyDef) {
        sendCombo(modifiers: modifiers, keysym: key.keysym, code: key.code)
    }

    func sendShortcut(_ spec: String) {
        guard let parsed = KeyCatalog.parse(spec) else { return }
        sendCombo(modifiers: parsed.modifiers, key: parsed.key)
    }

    func typeText(_ text: String) {
        guard let data = try? JSONEncoder().encode(text),
              let literal = String(data: data, encoding: .utf8) else { return }
        eval("CR.typeText(\(literal))")
    }

    func setClipboard(_ text: String) {
        guard let data = try? JSONEncoder().encode(text),
              let literal = String(data: data, encoding: .utf8) else { return }
        eval("CR.setClipboard(\(literal))")
    }

    func pasteRemote(_ text: String) {
        setClipboard(text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.sendCombo(modifiers: [.ctrl], keysym: 0x76, code: "KeyV")
        }
    }

    func ctrlAltDel() {
        eval("CR.ctrlAltDel()")
    }

    func releaseAll() {
        eval("CR.releaseAll()")
    }

    func setViewOnly(_ value: Bool) {
        eval("CR.setViewOnly(\(value ? "true" : "false"))")
    }

    func setQuality(_ quality: Int, compression: Int) {
        eval("CR.setQuality(\(quality), \(compression))")
    }

    func setScale(_ value: Bool) {
        eval("CR.setScale(\(value ? "true" : "false"))")
    }

    // MARK: - JavaScript bridge

    private func eval(_ javascript: String) {
        DispatchQueue.main.async { [weak self] in
            guard let webView = self?.webView else { return }
            webView.evaluateJavaScript(javascript) { _, error in
                if let error {
                    print("[CachyRemote] JS error: \(error.localizedDescription)")
                }
            }
        }
    }
}

extension RemoteSession: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch type {
            case "ready":
                self.webReady = true
                if let config = self.config, self.state.isConnecting == false, !self.state.isConnected {
                    self.sendConnect(config)
                }

            case "status":
                let value = body["state"] as? String ?? ""
                let detail = body["detail"] as? String ?? ""
                switch value {
                case "connecting":
                    self.state = .connecting
                case "connected":
                    self.state = .connected
                    self.wasConnected = true
                    self.reconnectAttempts = 0
                case "disconnected":
                    self.state = .disconnected
                    self.wasConnected = false
                case "failed":
                    self.state = .failed(detail.isEmpty ? "Falha na conexão" : detail)
                    if self.wasConnected || detail.localizedCaseInsensitiveContains("perdida") {
                        self.scheduleReconnect()
                    }
                default:
                    break
                }

            case "clipboard":
                if let text = body["text"] as? String, !text.isEmpty {
                    UIPasteboard.general.string = text
                    self.clipboardPayload = ClipboardPayload(text: text)
                }

            case "bell":
                self.bellCount += 1

            default:
                break
            }
        }
    }
}
