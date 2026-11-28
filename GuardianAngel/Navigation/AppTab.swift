import SwiftUI

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home, finance, habits, food, health, journal, profile

    var id: String { rawValue }

    var compactLabel: String {
        switch self {
        case .home: "Home"
        case .finance: "Money"
        case .habits: "Habits"
        case .food: "Food"
        case .health: "Health"
        case .journal: "Journal"
        case .profile: "Profile"
        }
    }

    var railLabel: String { compactLabel == "Money" ? "Finance" : compactLabel }

    var symbol: String {
        switch self {
        case .home: "square.grid.2x2"
        case .finance: "banknote"
        case .habits: "checklist"
        case .food: "fork.knife"
        case .health: "heart"
        case .journal: "book.closed"
        case .profile: "person.crop.circle"
        }
    }

    var eyebrow: String {
        switch self {
        case .home: "Trellis · state of you"
        case .finance: "Finance"
        case .habits: "Habits"
        case .food: "Food"
        case .health: "Health"
        case .journal: "Journal"
        case .profile: "Trellis · profile"
        }
    }

    static let tabBar: [AppTab] = [.home, .finance, .habits, .food, .health, .journal]
    static let rail: [AppTab] = [.home, .finance, .habits, .food, .journal, .health]

    /// `guardianangel://tab/habits` from a home-screen widget. Auth and bank redirects use other hosts.
    static func opened(from url: URL) -> AppTab? {
        guard url.scheme == "guardianangel", url.host == "tab" else { return nil }
        let name = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return AppTab(rawValue: name)
    }
}

enum WidgetLink {
    static var pendingTab: AppTab?
}

extension Notification.Name {
    static let openAppTab = Notification.Name("ga.openAppTab")
}
