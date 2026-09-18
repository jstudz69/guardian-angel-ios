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

                        VStack(alignment: .leading, spacing: 6) {
                            NightKicker(text: "Tonight", color: Theme.lime)
                            Text(reading.tonight)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text.opacity(0.8))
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
                        if let error = visibleError {
                            Text(error).font(.system(size: 13)).foregroundStyle(Theme.coral).padding(20)
                        }
                    }
                    .padding(.bottom, 88)
                }
                .refreshable {
                    await session.refreshSession()
                    await health.push(days: 7, force: true)
                }
            }
        }
        .background(Theme.bg)
        .task {
            await session.refreshSession()
            await health.handleForeground(api: session.api)
        }
    }

    private var visibleError: String? {
        let message = error ?? health.lastError
        guard let message, !Self.isSessionError(message) else { return nil }
        return message
    }

    private static func isSessionError(_ message: String) -> Bool {
        let text = message.lowercased()
        return (text.contains("session") && (text.contains("invalid") || text.contains("expired") || text.contains("missing")))
            || text.contains("jwt")
            || text.contains("sign in required")
            || text.contains("unauthorized")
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
        VStack(alignment: .leading, spacing: 12) {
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

    private func sync() async {
        syncing = true
        error = nil
        await session.refreshSession()
        await health.push(days: 7, force: true)
        if let message = health.lastError, !Self.isSessionError(message) {
            error = message
        }
        syncing = false
    }
}
