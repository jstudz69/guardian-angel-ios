import SwiftUI

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home
    case finance
    case habits
    case food
    case health
    case journal
    case calendar
    case profile

    var id: String { rawValue }

    var compactLabel: String {
        switch self {
        case .home: "Home"
        case .finance: "Money"
        case .habits: "Habits"
        case .food: "Food"
        case .health: "Health"
        case .journal: "Journal"
        case .calendar: "Cal"
        case .profile: "Profile"
        }
    }

    var railLabel: String {
        switch self {
        case .home: "Home"
        case .finance: "Finance"
        case .habits: "Habits"
        case .food: "Food"
        case .health: "Health"
        case .journal: "Journal"
        case .calendar: "Calendar"
        case .profile: "Profile"
        }
    }

    var eyebrow: String {
        switch self {
        case .home: "Guardian · Home"
        case .finance: "Guardian · Finance"
        case .habits: "Guardian · Habits"
        case .food: "Guardian · Food"
        case .health: "Guardian · Health"
        case .journal: "Guardian · Journal"
        case .calendar: "Guardian · Calendar"
        case .profile: "Guardian · Profile"
        }
    }

    static let tabBar: [AppTab] = [.home, .finance, .habits, .food, .health, .journal, .calendar]
    static let rail: [AppTab] = [.home, .finance, .habits, .food, .journal, .health, .calendar]
}
