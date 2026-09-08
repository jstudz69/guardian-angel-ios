import SwiftUI

struct HealthView: View {
    var onOpenProfile: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AppDataStore.self) private var store
    @Environment(HealthMetricsStore.self) private var health
    @State private var error: String?
    @State private var syncing = false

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
            NightHeader(
                tab: .health,
                eyebrow: "Health · \(Date.now.formatted(.dateTime.hour().minute()))",
                status: health.isUploading ? "uploading" : (reading.connected ? "live" : "off"),
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        ring(
                            "Strain",
                            value: reading.strainPct,
                            color: Theme.amber,
                            targetBand: reading.connected ? reading.targetStrainLowPct ... reading.targetStrainPct : nil
                        )
                        ring("Recovery", value: reading.recoveryPct, color: Theme.lime)
                        ring("Sleep", value: reading.sleepScorePct, color: Theme.ice)
                        energyBar(pct: reading.energyPct)
                    }
                    .padding(.horizontal, 20)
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
                        ledger(row)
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

                    HStack(spacing: 0) {
                        fuel("Protein · g", Int(food.proteinG), Int(MacroGoals.proteinG), Theme.lime)
                        fuel("Carbs · g", Int(food.carbsG), Int(MacroGoals.carbsG), Theme.ice)
                        fuel("Fat · g", Int(food.fatG), Int(MacroGoals.fatG), Theme.healthMagenta)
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

    private func ring(_ title: String, value: Int, color: Color, targetBand: ClosedRange<Int>? = nil) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Theme.fillTrack, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: CGFloat(min(100, max(0, value))) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                if let targetBand, targetBand.upperBound > targetBand.lowerBound {
                    Circle()
                        .trim(from: CGFloat(targetBand.lowerBound) / 100, to: CGFloat(targetBand.upperBound) / 100)
                        .stroke(Theme.ice.opacity(0.9), style: StrokeStyle(lineWidth: 6, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
                Text(value == 0 ? "—" : "\(value)")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.text)
            }
            .frame(width: 54, height: 54)
            NightKicker(text: title)
        }
        .frame(maxWidth: .infinity)
    }

    private func energyBar(pct: Int) -> some View {
        let fill = min(1, Double(pct) / 100)
        return VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Theme.hairlineStrong, lineWidth: 1)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.lime)
                    .frame(height: 48 * fill)
                    .padding(3)
            }
            .frame(width: 32, height: 54)
            NightKicker(text: "Energy")
        }
        .frame(maxWidth: .infinity)
    }

    private func ledger(_ row: HealthLedgerRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.name)
                    .font(.system(size: 16))
                    .foregroundStyle(row.inRange ? Theme.muted : Theme.text)
                Spacer()
                Text(row.valueLabel)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.text)
                if !row.unit.isEmpty {
                    Text(row.unit).font(TypeScale.kicker).foregroundStyle(Theme.dim)
                }
            }
            HStack(spacing: 10) {
                if let band = row.band {
                    HealthBandView(geom: band, color: row.color)
                } else if let stress = row.stress {
                    HealthSparkline(trace: stress)
                } else {
                    Spacer()
                }
                Text(row.deltaLabel)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(row.inRange ? Theme.dim : row.color)
                    .frame(minWidth: 72, alignment: .trailing)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(row.highlight ? Theme.text.opacity(0.03) : Color.clear)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func fuel(_ title: String, _ value: Int, _ goal: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            NightKicker(text: title, color: value > goal ? Theme.healthMagenta : Theme.faint)
            Text("\(value)")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(value > goal ? Theme.healthMagenta : Theme.text)
            + Text(" / \(goal)")
                .foregroundColor(Theme.text.opacity(0.35))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private func sync() async {
        syncing = true
        error = nil
        await health.push(days: 7, force: true)
        error = health.lastError
        syncing = false
    }
}

private struct HealthBandView: View {
    var geom: HealthBandGeom
    var color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fillTrack)
                Capsule()
                    .fill(Theme.text.opacity(0.12))
                    .frame(width: max(6, w * (geom.bandEndPct - geom.bandStartPct) / 100))
                    .offset(x: w * geom.bandStartPct / 100)
                Capsule()
                    .fill(Theme.text.opacity(0.55))
                    .frame(width: 2)
                    .offset(x: w * geom.goalPct / 100)
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .offset(x: w * geom.todayPct / 100 - 4)
            }
        }
        .frame(height: 10)
    }
}

private struct HealthSparkline: View {
    var trace: HealthStressTrace

    var body: some View {
        Canvas { context, size in
            guard let first = trace.points.first else { return }
            let maxX = trace.points.map(\.x).max() ?? 1
            let maxY: CGFloat = 20
            var path = Path()
            for (i, point) in trace.points.enumerated() {
                let x = (point.x / maxX) * size.width
                let y = (point.y / maxY) * size.height
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(Theme.lime.opacity(0.85)), lineWidth: 1.2)
            _ = first
        }
        .frame(height: 16)
    }
}
