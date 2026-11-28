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
                    let day = health.days.sorted { $0.date > $1.date }.first
                    VStack(alignment: .leading, spacing: 12) {
                        recoveryBay
                        synthesisBay
                        sleepBay(day)
                        vitalsBay(day)
                        activityBay(day, food: food)
                        syncBay

                        if !reading.rows.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                NightKicker(text: "Ledger")
                                    .padding(.horizontal, 4)
                                    .padding(.bottom, 8)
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
                            }
                            .instrumentCard()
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
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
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

    private var recoveryBay: some View {
        Button { focus = .recovery } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    NightKicker(text: "Recovery readiness index", color: Theme.lime)
                    Spacer()
                    StatusBadge(
                        text: reading.recoveryPct >= 67 ? "High readiness" : reading.recoveryPct >= 34 ? "Pace" : "Recover",
                        color: reading.recoveryPct >= 67 ? Theme.lime : Theme.amber
                    )
                }
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(reading.connected ? "\(reading.recoveryPct)" : "—")
                        .font(.system(size: 56, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text("/ 100")
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Text("Strain \(reading.strainPct)")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.amber)
                }
                NightSegments(filled: min(10, reading.recoveryPct / 10))
                HStack {
                    Text("Strain safe")
                    Spacer()
                    Text("Target band \(reading.targetStrainLowPct)–\(reading.targetStrainPct)")
                    Spacer()
                    Text("Peak")
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(Theme.muted)
            }
            .padding(16)
            .instrumentCard()
        }
        .buttonStyle(.plain)
    }

    private var synthesisBay: some View {
        VStack(alignment: .leading, spacing: 8) {
            NightKicker(text: "Guardian synthesis", color: Theme.lime)
            Text(reading.verdict)
                .font(.system(size: 15))
                .foregroundStyle(Theme.text.opacity(0.92))
            if !reading.support.isEmpty {
                Text(reading.support)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
            Text(reading.tonight)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text.opacity(0.8))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentCard()
    }

    private func sleepBay(_ day: HealthDay?) -> some View {
        let deep = (day?.sleepDeepMinutes ?? 0) / 60
        let rem = (day?.sleepRemMinutes ?? 0) / 60
        let core = (day?.sleepCoreMinutes ?? 0) / 60
        let awake = (day?.sleepAwakeMinutes ?? 0) / 60
        let hours = day?.sleepAsleepMinutes.map { $0 / 60 }
        return Button { focus = .sleep } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    NightKicker(text: "Sleep architecture · last night", color: Theme.amber)
                    Spacer()
                    Text("Target 8.0 hrs")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.muted)
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(hours.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 40, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text("hrs")
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Text(reading.sleepScorePct == 0 ? "No score" : "\(reading.sleepScorePct)% efficiency")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.lime)
                }
                HStack(spacing: 8) {
                    stage("Deep", deep, Theme.lime)
                    stage("REM", rem, Theme.ice)
                    stage("Core", core, Theme.amber)
                    stage("Awake", awake, Theme.coral)
                }
            }
            .padding(16)
            .instrumentCard()
        }
        .buttonStyle(.plain)
    }

    private func stage(_ name: String, _ hours: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name.uppercased())
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.muted)
            Text(hours > 0 ? String(format: "%.1fh", hours) : "—")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func vitalsBay(_ day: HealthDay?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Cardiovascular & autonomic", color: Theme.lime)
                Spacer()
                NightKicker(text: "Nominal vitals")
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                vitalCell("HRV", value: day?.hrvSdnnMs.map { "\(Int($0))" } ?? "—", unit: "ms", note: "SDNN") { focus = .recovery }
                vitalCell("Resting HR", value: day?.restingHeartRate.map { "\(Int($0))" } ?? "—", unit: "bpm", note: "Steady") { focus = .recovery }
                vitalCell("Resp rate", value: day?.respiratoryRate.map { String(format: "%.1f", $0) } ?? "—", unit: "rpm", note: "Breaths") { focus = .recovery }
                vitalCell("Blood O2", value: day?.oxygenSaturation.map { "\(Int($0 * ($0 <= 1 ? 100 : 1)))" } ?? "—", unit: "%", note: "SpO2") { focus = .recovery }
            }
        }
    }

    private func vitalCell(_ title: String, value: String, unit: String, note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                NightKicker(text: title)
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text(unit)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .instrumentCard()
        }
        .buttonStyle(.plain)
    }

    private func activityBay(_ day: HealthDay?, food: FoodTotals) -> some View {
        let steps = day?.steps ?? 0
        let goal = 10_000.0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Activity & kinetic exertion", color: Theme.lime)
                Spacer()
                Text(goal > 0 ? "\(Int(min(100, steps / goal * 100)))% of goal" : "")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.lime)
            }
            Button { focus = .strain } label: {
                HStack(alignment: .lastTextBaseline) {
                    Text(steps > 0 ? "\(Int(steps))" : "—")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text("/ 10,000 steps")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            NightSegments(filled: Int(min(10, steps / goal * 10)))
            HStack(spacing: 8) {
                miniStat("Active burn", day?.activeEnergyKcal.map { "\(Int($0)) kcal" } ?? "—")
                miniStat("Food today", food.count == 0 ? "—" : "\(Int(food.calories)) kcal")
                miniStat("Stand", day?.standHours.map { "\(Int($0)) hrs" } ?? "—")
            }
        }
        .padding(16)
        .instrumentCard()
    }

    private func miniStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            NightKicker(text: title)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.fill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var syncBay: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                NightKicker(text: "Apple HealthKit sync", color: Theme.lime)
                Spacer()
                StatusBadge(text: reading.connected ? "Active tunnel" : "Off", color: reading.connected ? Theme.lime : Theme.amber)
            }
            Text(reading.connected
                 ? "Read access is on. Last upload \(health.summary?.lastUploadedAt.map { String($0.prefix(16)) } ?? "just now")."
                 : "Sleep, heart, and movement stay empty until Apple Health is allowed.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            if !reading.connected || health.summary?.connected != true {
                NightAction(label: syncing || health.isUploading ? "Uploading…" : "Connect Apple Health", enabled: !syncing && !health.isUploading) {
                    Task { await sync() }
                }
            }
        }
        .padding(16)
        .instrumentCard()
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
