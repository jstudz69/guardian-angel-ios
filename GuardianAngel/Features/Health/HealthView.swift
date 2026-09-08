import SwiftUI

struct HealthView: View {
    var onOpenProfile: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AppDataStore.self) private var store
    @Environment(HealthMetricsStore.self) private var health
    @State private var error: String?
    @State private var syncing = false

    var body: some View {
        let summary = health.summary
        let connected = summary?.connected == true
        let today = summary?.today
        let food = dailyFoodTotals(store.data.foodLogs, date: dateKey())

        VStack(spacing: 0) {
            NightHeader(
                tab: .health,
                eyebrow: "Health · \(Date.now.formatted(.dateTime.hour().minute()))",
                status: health.isUploading ? "uploading" : (connected ? "live" : "off"),
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if connected {
                        HStack(spacing: 8) {
                            ring("Strain", value: strainScore, color: Theme.amber)
                            ring("Recovery", value: recoveryScore, color: Theme.lime)
                            ring("Sleep", value: sleepScore, color: Theme.ice)
                            energyBar
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 16)

                        Text(verdict)
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.text.opacity(0.92))
                            .padding(20)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                        HStack {
                            NightKicker(text: "Reading")
                            Spacer()
                            NightKicker(text: "Vs baseline")
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 11)
                        .padding(.bottom, 5)

                        ledgerRow("Sleep", value: sleepLabel, unit: "", note: nil)
                        ledgerRow("Resting heart rate", value: today?.restingHeartRate.map { "\(Int($0))" } ?? "—", unit: "bpm", note: nil)
                        ledgerRow("Steps", value: today?.steps.map { formatted($0) } ?? "—", unit: "", note: "Today")
                        ledgerRow("Active energy", value: today?.activeEnergyKcal.map { "\(Int($0))" } ?? "—", unit: "kcal", note: nil)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("No overnight vitals yet.")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(Theme.text)
                            Text("Allow Apple Health once. Sleep, steps, and heart rate then upload live.")
                                .font(TypeScale.body)
                                .foregroundStyle(Theme.muted)
                            NightAction(label: syncing || health.isUploading ? "Uploading…" : "Connect Apple Health", enabled: !syncing && !health.isUploading) {
                                Task { await sync() }
                            }
                        }
                        .padding(20)
                    }

                    if let flags = summary?.flags, !flags.isEmpty {
                        Text(flags.joined(separator: " · ").replacingOccurrences(of: "_", with: " "))
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.amber)
                            .padding(20)
                    }
                    if let error = error ?? health.lastError {
                        Text(error).font(.system(size: 13)).foregroundStyle(Theme.coral).padding(20)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        NightKicker(text: "Tonight", color: Theme.lime)
                        Text(connected
                             ? "In bed a little earlier — let tonight refill what today spent."
                             : "Connect Apple Health so sleep and movement stay on the board.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.text.opacity(0.8))
                    }
                    .padding(20)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    HStack(spacing: 0) {
                        fuel("Protein · g", Int(food.proteinG), Int(MacroGoals.proteinG), Theme.lime)
                        fuel("Carbs · g", Int(food.carbsG), Int(MacroGoals.carbsG), Theme.ice)
                        fuel("Fat · g", Int(food.fatG), Int(MacroGoals.fatG), Theme.coral)
                    }
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                }
                .padding(.bottom, 88)
            }
            .refreshable {
                await health.push(days: 7, force: true)
            }
        }
        .background(Theme.bg)
        .task { await health.handleForeground(api: session.api) }
    }

    private var sleepLabel: String {
        if let hours = health.summary?.lastNightSleepHours {
            return String(format: "%.1fh", hours)
        }
        if let minutes = health.summary?.today?.sleepAsleepMinutes {
            return String(format: "%.1fh", minutes / 60)
        }
        return "—"
    }

    private var sleepScore: Int {
        if let hours = health.summary?.lastNightSleepHours { return min(99, Int((hours / 8) * 100)) }
        if let minutes = health.summary?.today?.sleepAsleepMinutes { return min(99, Int((minutes / 480) * 100)) }
        return 0
    }

    private var strainScore: Int {
        guard let steps = health.summary?.today?.steps else { return 0 }
        return min(99, Int(steps / 100))
    }

    private var recoveryScore: Int {
        sleepScore
    }

    private var verdict: String {
        if sleepScore == 0 {
            return "Waiting on a night of HealthKit before the reading can lock."
        }
        if sleepScore < 70 {
            return "You’re carrying a short night. Recovery is under the usual band."
        }
        return "Body is on the board. Sleep and movement are reporting."
    }

    private func ring(_ title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Theme.fillTrack, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: CGFloat(value) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                Text(value == 0 ? "—" : "\(value)")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.text)
            }
            .frame(width: 54, height: 54)
            NightKicker(text: title)
        }
        .frame(maxWidth: .infinity)
    }

    private var energyBar: some View {
        let kcal = health.summary?.today?.activeEnergyKcal ?? 0
        let pct = min(1, kcal / 600)
        return VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Theme.hairlineStrong, lineWidth: 1)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.lime)
                    .frame(height: 48 * pct)
                    .padding(3)
            }
            .frame(width: 32, height: 54)
            NightKicker(text: "Energy")
        }
        .frame(maxWidth: .infinity)
    }

    private func ledgerRow(_ name: String, value: String, unit: String, note: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.system(size: 16)).foregroundStyle(Theme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Theme.text)
            if !unit.isEmpty {
                Text(unit).font(TypeScale.kicker).foregroundStyle(Theme.dim)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func fuel(_ title: String, _ value: Int, _ goal: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            NightKicker(text: title, color: value > goal ? Theme.coral : Theme.faint)
            Text("\(value)")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(value > goal ? Theme.coral : Theme.text)
            + Text(" / \(goal)")
                .foregroundColor(Theme.text.opacity(0.35))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private func formatted(_ value: Double) -> String {
        let n = Int(value)
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private func sync() async {
        syncing = true
        error = nil
        await health.push(days: 7, force: true)
        error = health.lastError
        syncing = false
    }
}
