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

    var eyebrow: String {
        switch self {
        case .home: "Guardian · state of you"
        case .finance: "Finance"
        case .habits: "Habits"
        case .food: "Food"
        case .health: "Health"
        case .journal: "Journal"
        case .profile: "Guardian · profile"
        }
    }

    static let tabBar: [AppTab] = [.home, .finance, .habits, .food, .health, .journal]
    static let rail: [AppTab] = [.home, .finance, .habits, .food, .journal, .health]
}
