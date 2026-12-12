import Foundation

// MARK: - Modifiers

enum Modifier: String, Codable, CaseIterable, Identifiable, Hashable {
    case ctrl
    case alt
    case shift
    case superKey = "super"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ctrl: return "Ctrl"
        case .alt: return "Alt"
        case .shift: return "Shift"
        case .superKey: return "Super"
        }
    }

    var symbol: String {
        switch self {
        case .ctrl: return "control"
        case .alt: return "option"
        case .shift: return "shift"
        case .superKey: return "command"
        }
    }

    var keysym: UInt32 {
        switch self {
        case .ctrl: return 0xffe3
        case .alt: return 0xffe9
        case .shift: return 0xffe1
        case .superKey: return 0xffeb
        }
    }

    var keyCode: String {
        switch self {
        case .ctrl: return "ControlLeft"
        case .alt: return "AltLeft"
        case .shift: return "ShiftLeft"
        case .superKey: return "MetaLeft"
        }
    }

    init?(token: String) {
        switch token.lowercased() {
        case "ctrl", "control": self = .ctrl
        case "alt", "option", "opt": self = .alt
        case "shift": self = .shift
        case "super", "meta", "win", "cmd", "command": self = .superKey
        default: return nil
        }
    }
}

// MARK: - Key catalog

struct KeyDef: Hashable {
    let keysym: UInt32
    let code: String
}

enum KeyCatalog {
    static let named: [String: KeyDef] = {
        var map: [String: KeyDef] = [
            "esc": KeyDef(keysym: 0xff1b, code: "Escape"),
            "escape": KeyDef(keysym: 0xff1b, code: "Escape"),
            "tab": KeyDef(keysym: 0xff09, code: "Tab"),
            "enter": KeyDef(keysym: 0xff0d, code: "Enter"),
            "return": KeyDef(keysym: 0xff0d, code: "Enter"),
            "backspace": KeyDef(keysym: 0xff08, code: "Backspace"),
            "delete": KeyDef(keysym: 0xffff, code: "Delete"),
            "del": KeyDef(keysym: 0xffff, code: "Delete"),
            "space": KeyDef(keysym: 0x20, code: "Space"),
            "left": KeyDef(keysym: 0xff51, code: "ArrowLeft"),
            "right": KeyDef(keysym: 0xff53, code: "ArrowRight"),
            "up": KeyDef(keysym: 0xff52, code: "ArrowUp"),
            "down": KeyDef(keysym: 0xff54, code: "ArrowDown"),
            "home": KeyDef(keysym: 0xff50, code: "Home"),
            "end": KeyDef(keysym: 0xff57, code: "End"),
            "pageup": KeyDef(keysym: 0xff55, code: "PageUp"),
            "pagedown": KeyDef(keysym: 0xff56, code: "PageDown"),
            "insert": KeyDef(keysym: 0xff63, code: "Insert"),
            "print": KeyDef(keysym: 0xff61, code: "PrintScreen"),
            "pause": KeyDef(keysym: 0xff13, code: "Pause"),
            "menu": KeyDef(keysym: 0xff67, code: "ContextMenu"),
            "capslock": KeyDef(keysym: 0xffe5, code: "CapsLock"),
            "caps": KeyDef(keysym: 0xffe5, code: "CapsLock"),
            "plus": KeyDef(keysym: 0x2b, code: ""),
            "minus": KeyDef(keysym: 0x2d, code: ""),
            "comma": KeyDef(keysym: 0x2c, code: ""),
            "period": KeyDef(keysym: 0x2e, code: ""),
            "slash": KeyDef(keysym: 0x2f, code: ""),
            "semicolon": KeyDef(keysym: 0x3b, code: ""),
            "quote": KeyDef(keysym: 0x27, code: ""),
            "backslash": KeyDef(keysym: 0x5c, code: ""),
            "bracketleft": KeyDef(keysym: 0x5b, code: ""),
            "bracketright": KeyDef(keysym: 0x5d, code: "")
        ]
        let fKeys: [UInt32] = [0xffbe, 0xffbf, 0xffc0, 0xffc1, 0xffc2, 0xffc3,
                               0xffc4, 0xffc5, 0xffc6, 0xffc7, 0xffc8, 0xffc9]
        for (index, keysym) in fKeys.enumerated() {
            map["f\(index + 1)"] = KeyDef(keysym: keysym, code: "F\(index + 1)")
        }
        return map
    }()

    static func def(for token: String) -> KeyDef? {
        let lower = token.lowercased()
        if let named = named[lower] { return named }
        if let scalar = token.unicodeScalars.first, token.unicodeScalars.count == 1,
           scalar.isASCII, scalar.value >= 0x20 {
            return KeyDef(keysym: scalar.value, code: "")
        }
        return nil
    }

    static func parse(_ spec: String) -> (modifiers: [Modifier], key: KeyDef)? {
        let parts = spec.split(separator: "+").map(String.init)
        guard !parts.isEmpty else { return nil }
        var modifiers: [Modifier] = []
        var key: KeyDef?
        for part in parts {
            if let modifier = Modifier(token: part) {
                modifiers.append(modifier)
            } else if let candidate = def(for: part) {
                key = candidate
            }
        }
        guard let key else { return nil }
        return (modifiers, key)
    }
}

// MARK: - Quick actions

struct QuickAction: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case agent
        case keys
        case text

        var id: String { rawValue }

        var label: String {
            switch self {
            case .agent: return "Agente do PC"
            case .keys: return "Teclas"
            case .text: return "Texto"
            }
        }
    }

    var id = UUID()
    var label: String
    var symbol: String
    var kind: Kind
    var payload: String
    var confirm = false
    var destructive = false
}

// MARK: - Host

struct Host: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String = ""
    var address: String = ""
    var wsPort: Int = 6080
    var wsPath: String = "/websockify"
    var useTLS: Bool = false
    var agentPort: Int = 8765
    var mac: String = ""
    var quickActions: [QuickAction] = Host.defaultActions
    var createdAt = Date()
    var lastConnected: Date?

    static var sample: Host { Host() }

    var displayAddress: String { address.isEmpty ? "Sem endereço" : address }

    var webSocketURL: URL? {
        let host = normalizedAddress
        guard !host.isEmpty else { return nil }
        var path = wsPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.isEmpty { path = "/websockify" }
        if !path.hasPrefix("/") { path = "/" + path }
        let scheme = useTLS ? "wss" : "ws"
        let port = (1...65535).contains(wsPort) ? wsPort : 6080
        return URL(string: "\(scheme)://\(host):\(port)\(path)")
    }

    var agentBaseURL: URL? {
        let host = normalizedAddress
        guard !host.isEmpty else { return nil }
        let port = (1...65535).contains(agentPort) ? agentPort : 8765
        return URL(string: "http://\(host):\(port)/")
    }

    var normalizedAddress: String {
        var value = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("ws://") { value = String(value.dropFirst(5)) }
        if value.hasPrefix("wss://") { value = String(value.dropFirst(6)) }
        if value.hasPrefix("http://") { value = String(value.dropFirst(7)) }
        if value.hasPrefix("https://") { value = String(value.dropFirst(8)) }
        if value.hasSuffix("/") { value = String(value.dropLast()) }
        if value.contains(":"), !value.hasPrefix("["), !value.contains("]") {
            value = "[\(value)]"
        }
        return value
    }

    var hasMAC: Bool { !WakeOnLAN.normalizeMAC(mac).isEmpty }

    static var defaultActions: [QuickAction] {
        [
            QuickAction(label: "Travar", symbol: "lock.fill", kind: .agent, payload: "lock"),
            QuickAction(label: "Terminal", symbol: "terminal.fill", kind: .agent, payload: "launch:org.kde.konsole"),
            QuickAction(label: "Arquivos", symbol: "folder.fill", kind: .agent, payload: "launch:org.kde.dolphin"),
            QuickAction(label: "Navegador", symbol: "safari.fill", kind: .agent, payload: "launch:firefox"),
            QuickAction(label: "Captura", symbol: "camera.viewfinder", kind: .agent, payload: "screenshot"),
            QuickAction(label: "Área de trabalho", symbol: "rectangle.on.rectangle", kind: .keys, payload: "super+d"),
            QuickAction(label: "Visão geral", symbol: "square.grid.2x2", kind: .keys, payload: "super+w"),
            QuickAction(label: "Workspace 1", symbol: "1.square", kind: .keys, payload: "super+1"),
            QuickAction(label: "Workspace 2", symbol: "2.square", kind: .keys, payload: "super+2"),
            QuickAction(label: "Play/Pause", symbol: "playpause.fill", kind: .agent, payload: "media_play_pause"),
            QuickAction(label: "Mudo", symbol: "speaker.slash.fill", kind: .agent, payload: "mute"),
            QuickAction(label: "Reiniciar", symbol: "arrow.clockwise", kind: .agent, payload: "reboot", confirm: true, destructive: true),
            QuickAction(label: "Desligar", symbol: "power", kind: .agent, payload: "shutdown", confirm: true, destructive: true)
        ]
    }
}

// MARK: - Settings

struct AppSettings: Codable, Equatable {
    var quality: Int = 6
    var compression: Int = 2
    var scaleViewport: Bool = true
    var resizeSession: Bool = false
    var viewOnly: Bool = false
    var keepAwake: Bool = true
    var haptics: Bool = true
    var autoReconnect: Bool = true

    static let `default` = AppSettings()

    var qualityLabel: String {
        switch quality {
        case 0...3: return "Baixa"
        case 4...6: return "Média"
        case 7...8: return "Alta"
        default: return "Ultra"
        }
    }
}

// MARK: - Secrets

enum SecretKey {
    static func vnc(_ id: UUID) -> String { "\(id.uuidString).vnc" }
    static func agent(_ id: UUID) -> String { "\(id.uuidString).agent" }
}

// MARK: - Agent action parsing

enum AgentActionSpec {
    static func parse(_ payload: String) -> (action: String, arg: String?) {
        guard let separator = payload.firstIndex(of: ":") else {
            return (payload, nil)
        }
        let action = String(payload[..<separator])
        let arg = String(payload[payload.index(after: separator)...])
        return (action, arg.isEmpty ? nil : arg)
    }
}
