import Foundation

enum AppConfig {
    /// Express API from the sibling `guardian-angel` repo (`npm run server`).
    /// Simulator: localhost. Device: your Mac's LAN IP, same Wi‑Fi.
    static let apiBaseURL = URL(string: "http://127.0.0.1:3001")!
}
