import SwiftUI

/// Night Instrument palette — keep in lockstep with `constants/nightInstrumentUi.ts`.
enum Theme {
    static let bg = Color(red: 17 / 255, green: 19 / 255, blue: 16 / 255)
    static let bgRaised = Color(red: 23 / 255, green: 21 / 255, blue: 15 / 255)
    static let text = Color(red: 242 / 255, green: 244 / 255, blue: 238 / 255)
    static let lime = Color(red: 199 / 255, green: 244 / 255, blue: 91 / 255)
    static let amber = Color(red: 232 / 255, green: 163 / 255, blue: 61 / 255)
    static let coral = Color(red: 200 / 255, green: 99 / 255, blue: 47 / 255)
    static let hairline = text.opacity(0.10)
    static let hairlineStrong = text.opacity(0.28)
    static let muted = text.opacity(0.65)
    static let faint = text.opacity(0.45)
    static let dim = text.opacity(0.40)
    static let quiet = text.opacity(0.30)
    static let fill = text.opacity(0.10)
    static let fillTrack = text.opacity(0.14)
    static let urgentFill = lime.opacity(0.06)
    static let ice = Color(red: 107 / 255, green: 144 / 255, blue: 236 / 255)
}

enum TypeScale {
    static let kicker: Font = .system(size: 11, weight: .medium, design: .monospaced)
    static let body: Font = .system(size: 15, weight: .regular)
    static let title: Font = .system(size: 22, weight: .semibold)
    static let readout: Font = .system(size: 72, weight: .medium)
    static let display: Font = .system(size: 22, weight: .medium)
}
