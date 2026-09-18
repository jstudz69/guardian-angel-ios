import SwiftUI

struct HealthView: View {
    var onOpenProfile: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AppDataStore.self) private var store
    @Environment(HealthMetricsStore.self) private var health
    @State private var error: String?
    @State private var syncing = false
    @State private var focus: HealthFocus?

    private var reading: HealthReading {
        HealthReadingBuilder.build(
            days: health.days,
            workouts: health.workouts,
            connected: health.summary?.connected == true || !health.days.isEmpty
        )
    }

    var body: some View {
        let food = dailyFoodTotals(store.data.foodLogs, date: dateKey())

        VStack(spacing: 0) {
            if let focus {
                HealthMetricDetailView(
                    focus: focus,
                    reading: reading,
                    days: health.days,
                    workouts: health.workouts,
                    onBack: { self.focus = nil }
                )
            } else {
                NightHeader(
                    tab: .health,
                    eyebrow: "Health · \(Date.now.formatted(.dateTime.hour().minute()))",
                    status: health.isUploading ? "uploading" : (reading.connected ? "live" : "off"),
                    onOpenProfile: onOpenProfile
                )
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        nutrition(food)

                        HStack(spacing: 10) {
                            ringButton(
                                .recovery,
                                value: reading.recoveryPct,
                                caption: reading.recoveryPct >= 67 ? "ready" : reading.recoveryPct >= 34 ? "pace" : reading.recoveryPct == 0 ? nil : "recover"
                            )
                            ringButton(
                                .sleep,
                                value: reading.sleepScorePct,
                                caption: reading.sleepScorePct == 0 ? nil : reading.sleepScorePct >= 70 ? "on target" : "short"
                            )
                            ringButton(
                                .strain,
                                value: reading.strainPct,
                                caption: reading.connected ? "aim \(reading.targetStrainLowPct)–\(reading.targetStrainPct)" : nil,
                                targetBand: reading.connected
                                    ? reading.targetStrainLowPct ... reading.targetStrainPct
                                    : nil
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(reading.verdict)
                                .font(.system(size: 18))
                                .foregroundStyle(Theme.text.opacity(0.92))
                            if !reading.support.isEmpty {
                                Text(reading.support)
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        .padding(20)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                        if !reading.connected {
                            VStack(alignment: .leading, spacing: 12) {
                                NightAction(label: syncing || health.isUploading ? "Uploading…" : "Connect Apple Health", enabled: !syncing && !health.isUploading) {
                                    Task { await sync() }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 12)
                        }

                        HStack {
                            NightKicker(text: "Reading")
                            Spacer()
                            NightKicker(text: "Vs baseline")
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 11)
                        .padding(.bottom, 5)

                        ForEach(reading.rows) { row in
                            Button {
                                if row.id == "stress" { focus = .stress }
                                else if row.id == "sleep" { focus = .sleep }
                                else if row.id == "strain" { focus = .strain }
                                else if ["hrv", "rhr", "temperature", "respiratory", "spo2"].contains(row.id) {
                                    focus = .recovery
                                }
                            } label: {
                                HealthLedgerRowView(row: row)
                            }
                            .buttonStyle(.plain)
                        }

                        if let flags = health.summary?.flags, !flags.isEmpty {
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
                            Text(reading.tonight)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text.opacity(0.8))
                        }
                        .padding(20)
                        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                    .padding(.bottom, 88)
                }
                .refreshable {
                    await health.push(days: 7, force: true)
                }
            }
        }
        .background(Theme.bg)
        .task { await health.handleForeground(api: session.api) }
    }

    private func ringButton(
        _ item: HealthFocus,
        value: Int,
        caption: String? = nil,
        targetBand: ClosedRange<Int>? = nil
    ) -> some View {
        Button {
            focus = item
        } label: {
            HealthRingView(
                title: item.title,
                value: value,
                color: item.ringColor,
                targetBand: targetBand,
                caption: caption
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
    }

    private func nutrition(_ today: FoodTotals) -> some View {
        let series = (0 ..< 7).reversed().map { offset -> (String, FoodTotals) in
            let day = addDays(dateKey(), -offset)
            return (day, dailyFoodTotals(store.data.foodLogs, date: day))
        }
        let calorieTrace = nutritionTrace(series.map { $0.1.calories }, goal: MacroGoals.calories)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                NightKicker(text: "Today’s food")
                Spacer()
                NightKicker(text: today.count == 0 ? "not logged" : "\(Int(today.calories)) kcal")
            }
            Text("Calories and macros from meals you logged in Food. This is not an Apple Health metric.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            HealthSparkline(trace: calorieTrace, color: Theme.lime)
                .frame(height: 36)
            EnergyGaugeView(value: today.calories, goal: MacroGoals.calories)
            HStack(spacing: 12) {
                FoodPieMeter(title: "Protein", value: today.proteinG, goal: MacroGoals.proteinG, unit: "g", color: Theme.lime)
                FoodPieMeter(title: "Carbs", value: today.carbsG, goal: MacroGoals.carbsG, unit: "g", color: Theme.ice)
                FoodPieMeter(title: "Fat", value: today.fatG, goal: MacroGoals.fatG, unit: "g", color: Theme.amber)
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func nutritionTrace(_ values: [Double], goal: Double) -> HealthStressTrace {
        let points = values.enumerated().map { index, value -> CGPoint in
            let scaled = goal > 0 ? min(18, max(3, 18 - (value / goal) * 14)) : 12
            return CGPoint(x: CGFloat(index) / 6 * 600, y: scaled)
        }
        let peak = points.min { $0.y < $1.y } ?? CGPoint(x: 0, y: 12)
        return HealthStressTrace(points: points, peak: peak, current: points.last ?? peak)
    }

    private func sync() async {
        syncing = true
        error = nil
        await health.push(days: 7, force: true)
        error = health.lastError
        syncing = false
    }
}
