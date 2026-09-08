import SwiftUI
import UIKit

struct NightKicker: View {
    var text: String
    var color: Color = Theme.faint

    var body: some View {
        Text(text)
            .font(TypeScale.kicker)
            .tracking(1.3)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

struct NightButton: View {
    var label: String
    var variant: Variant = .solid
    var enabled: Bool = true
    var action: () -> Void

    enum Variant { case solid, ghost }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: variant == .solid ? .infinity : nil)
                .background(variant == .solid ? Theme.lime : Color.clear)
                .foregroundStyle(variant == .solid ? Theme.bg : Theme.lime)
                .overlay {
                    if variant == .ghost {
                        Rectangle().stroke(Theme.hairlineStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

struct NightChip: View {
    var label: String
    var on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(TypeScale.kicker)
                .tracking(0.8)
                .textCase(.uppercase)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .foregroundStyle(on ? Theme.bg : Theme.muted)
                .background(on ? Theme.lime : Theme.fill)
        }
        .buttonStyle(.plain)
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
    }
}

struct NightMeter: View {
    var pct: Double
    var color: Color = Theme.lime

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.fillTrack)
                Rectangle()
                    .fill(color)
                    .frame(width: geo.size.width * min(1, max(0, pct / 100)))
            }
        }
        .frame(height: 5)
    }
}

struct NightSegments: View {
    var filled: Int
    var total: Int = 10
    var overflow = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0 ..< total, id: \.self) { index in
                Rectangle()
                    .fill(barColor(index))
            }
        }
        .frame(height: 9)
    }

    private func barColor(_ index: Int) -> Color {
        if overflow, index == total - 1 { return Theme.coral }
        return index < filled ? Theme.lime : Theme.fillTrack
    }
}

struct NightAction: View {
    var label: String
    var solid = true
    var enabled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(TypeScale.kicker)
                .tracking(0.8)
                .textCase(.uppercase)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(solid ? Theme.lime : Color.clear)
                .foregroundStyle(solid ? Theme.bg : Theme.text.opacity(0.85))
                .overlay {
                    if !solid {
                        Rectangle().stroke(Theme.hairlineStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

enum NightUrgency {
    case high, mid, low

    var mark: String {
        switch self {
        case .high: "▲"
        case .mid: "●"
        case .low: "—"
        }
    }

    var color: Color {
        switch self {
        case .high: Theme.lime
        case .mid: Theme.amber
        case .low: Theme.quiet
        }
    }
}

struct NightSignalRow: View {
    var urgency: NightUrgency
    var name: String
    var detail: String
    var value: String
    var delta: String
    var highlight = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Text(urgency.mark)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(urgency.color)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(value)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(highlight || urgency == .high ? Theme.lime : urgency == .mid ? Theme.amber : Theme.text)
                    Text(delta)
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.dim)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(highlight ? Theme.urgentFill : Color.clear)
            .overlay(alignment: .leading) {
                if highlight {
                    Rectangle().fill(Theme.lime).frame(width: 3)
                }
            }
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
}

struct NightField: View {
    var title: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var secure: Bool = false

    var body: some View {
        Group {
            if secure {
                SecureField(title, text: $text)
            } else {
                TextField(title, text: $text)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
            }
        }
        .padding(14)
        .background(Theme.fill)
        .foregroundStyle(Theme.text)
        .tint(Theme.lime)
    }
}
