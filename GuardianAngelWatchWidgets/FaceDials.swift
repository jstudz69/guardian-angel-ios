import SwiftUI
import WidgetKit

enum FaceColor {
    static let tasks = Color(red: 197 / 255, green: 242 / 255, blue: 89 / 255)
    static let spend = Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
    static let recovery = Color(red: 199 / 255, green: 244 / 255, blue: 91 / 255)
    static let protein = tasks
    static let calories = Color(red: 255 / 255, green: 59 / 255, blue: 48 / 255)
    static let due = Color(red: 255 / 255, green: 185 / 255, blue: 86 / 255)
}

extension View {
    func facePlate() -> some View {
        containerBackground(for: .widget) {
            AccessoryWidgetBackground()
        }
    }
}

struct TasksDial: View {
    @Environment(\.widgetFamily) private var family
    var done: Int
    var total: Int
    var live: Bool

    private var fraction: Double {
        total > 0 ? min(1, Double(done) / Double(total)) : 0
    }

    private var caption: String {
        live && total > 0 ? "\(done)/\(total)" : "—"
    }

    var body: some View {
        if family == .accessoryCorner {
            Text(caption)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .widgetLabel {
                    Gauge(value: fraction) {
                        Text("TASKS")
                    }
                    .gaugeStyle(.accessoryLinear)
                    .tint(FaceColor.tasks)
                }
        } else {
            Gauge(value: fraction) {
                Text(caption)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            .gaugeStyle(.accessoryCircular)
            .tint(FaceColor.tasks)
        }
    }
}

struct SpendDial: View {
    @Environment(\.widgetFamily) private var family
    var percent: Int
    var hasBudget: Bool
    var live: Bool

    private var fraction: Double {
        hasBudget ? min(1, Double(max(percent, 0)) / 100) : 0
    }

    private var caption: String {
        live && hasBudget ? "\(percent)%" : "—"
    }

    var body: some View {
        let dial = Gauge(value: fraction) {
            Text(" ")
        } currentValueLabel: {
            Text(caption)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(FaceColor.spend)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
        }
        .gaugeStyle(.accessoryCircular)
        .tint(FaceColor.spend)

        if family == .accessoryCorner {
            dial.widgetLabel("SPEND")
        } else {
            dial
        }
    }
}

struct DueDial: View {
    var time: String
    var title: String
    var live: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text("DUE")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(FaceColor.due)
            Text(live && !time.isEmpty ? time : "—")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            if live, !title.isEmpty {
                Text(title)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
        }
    }
}

struct ProteinDial: View {
    var grams: Double
    var goal: Double
    var live: Bool

    var body: some View {
        Gauge(value: goal > 0 ? min(1, grams / goal) : 0) {
            Text("P")
        } currentValueLabel: {
            Text(live ? "\(Int(grams.rounded()))P" : "—")
                .foregroundStyle(FaceColor.protein)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .gaugeStyle(.accessoryCircular)
        .tint(FaceColor.protein)
    }
}

struct RecoveryDial: View {
    var strain: Int
    var sleep: Int
    var recovery: Int
    var strainTarget: Int
    var live: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            score("STR", strainText, strainTint)
            score("SLP", sleepText, sleepTint)
            score("REC", recoveryText, recoveryTint)
        }
    }

    private var strainText: String {
        live && (strain > 0 || strainTarget > 0) ? "\(strain)" : "—"
    }

    private var sleepText: String {
        live && sleep > 0 ? "\(sleep)" : "—"
    }

    private var recoveryText: String {
        live && recovery > 0 ? "\(recovery)" : "—"
    }

    private var strainTint: Color {
        strain > strainTarget ? FaceColor.calories : FaceColor.tasks
    }

    private var sleepTint: Color {
        sleep >= 70 ? FaceColor.tasks : FaceColor.calories
    }

    private var recoveryTint: Color {
        if recovery >= 67 { return FaceColor.recovery }
        if recovery >= 34 { return FaceColor.due }
        return FaceColor.calories
    }

    private func score(_ name: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 2) {
            Text(name)
                .font(.system(size: 7, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
            Text(value)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(value == "—" ? .white.opacity(0.45) : tint)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

struct CaloriesDial: View {
    var kcal: Int
    var goal: Int
    var live: Bool

    var body: some View {
        let cap = max(goal, 1)
        Gauge(value: min(1, Double(max(kcal, 0)) / Double(cap))) {
            Text("KCAL")
        } currentValueLabel: {
            Text(live ? "\(kcal)" : "—")
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .gaugeStyle(.accessoryCircular)
        .tint(FaceColor.calories)
    }
}
