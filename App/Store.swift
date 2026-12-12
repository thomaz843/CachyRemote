import Foundation
import UIKit

final class AppStore: ObservableObject {
    @Published var hosts: [Host] {
        didSet { saveHosts() }
    }
    @Published var settings: AppSettings {
        didSet { saveSettings() }
    }

    private let hostsKey = "cachyremote.hosts.v1"
    private let settingsKey = "cachyremote.settings.v1"
    private var loading = false

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: hostsKey),
           let decoded = try? JSONDecoder().decode([Host].self, from: data) {
            hosts = decoded
        } else {
            hosts = []
        }
        if let data = defaults.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = .default
        }
    }

    func host(id: UUID) -> Host? {
        hosts.first { $0.id == id }
    }

    func upsert(_ host: Host) {
        if let index = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[index] = host
        } else {
            hosts.append(host)
        }
    }

    func delete(_ host: Host) {
        Keychain.delete(SecretKey.vnc(host.id))
        Keychain.delete(SecretKey.agent(host.id))
        hosts.removeAll { $0.id == host.id }
    }

    func touch(_ hostID: UUID) {
        guard let index = hosts.firstIndex(where: { $0.id == hostID }) else { return }
        hosts[index].lastConnected = Date()
    }

    func addAction(_ action: QuickAction, to hostID: UUID) {
        guard let index = hosts.firstIndex(where: { $0.id == hostID }) else { return }
        if let existing = hosts[index].quickActions.firstIndex(where: { $0.payload == action.payload && $0.kind == action.kind }) {
            hosts[index].quickActions[existing] = action
        } else {
            hosts[index].quickActions.append(action)
        }
    }

    func removeAction(payload: String, kind: QuickAction.Kind, from hostID: UUID) {
        guard let index = hosts.firstIndex(where: { $0.id == hostID }) else { return }
        hosts[index].quickActions.removeAll { $0.payload == payload && $0.kind == kind }
    }

    func isPinned(payload: String, kind: QuickAction.Kind, hostID: UUID) -> Bool {
        guard let host = host(id: hostID) else { return false }
        return host.quickActions.contains { $0.payload == payload && $0.kind == kind }
    }

    // MARK: - Persistence

    private func saveHosts() {
        guard !loading else { return }
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        UserDefaults.standard.set(data, forKey: hostsKey)
    }

    private func saveSettings() {
        guard !loading else { return }
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: settingsKey)
    }
}

enum Haptics {
    static func tap(_ enabled: Bool = true) {
        guard enabled else { return }
        DispatchQueue.main.async {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    static func success(_ enabled: Bool = true) {
        guard enabled else { return }
        DispatchQueue.main.async {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    static func error(_ enabled: Bool = true) {
        guard enabled else { return }
        DispatchQueue.main.async {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
