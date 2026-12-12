import SwiftUI

@main
struct CachyRemoteApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            HostsView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

enum Theme {
    static let accent = Color(red: 0.31, green: 0.82, blue: 0.78)
    static let background = Color(red: 0.035, green: 0.045, blue: 0.065)
    static let card = Color.white.opacity(0.055)
    static let stroke = Color.white.opacity(0.08)
    static let muted = Color(red: 0.55, green: 0.61, blue: 0.70)
}
