import SwiftUI

struct HealthMetricDetailView: View {
    var focus: HealthFocus
    var reading: HealthReading
    var days: [HealthDay]
    var workouts: [HealthWorkout]
    var onBack: () -> Void

    private var color: Color { focus.ringColor }

    private var ringValue: Int {
        switch focus {
        case .recovery: reading.recoveryPct
        case .sleep: reading.sleepScorePct
        case .strain: reading.strainPct
        case .stress: reading.stressPct
        }
    }

    private var strainBand: ClosedRange<Int>? {
        guard focus == .strain, reading.connected else { return nil }
        return reading.targetStrainLowPct ... reading.targetStrainPct
    }

    private var copy: (String, String) {
        switch focus {
        case .recovery:
            let band = reading.recoveryPct >= 67 ? "Ready to train." : reading.recoveryPct >= 34 ? "Pace the session." : "Not primed for hard exercise."
            return (
                reading.recoveryPct == 0 ? "Recovery is waiting on overnight HRV, resting heart rate, and sleep." : "Recovery is \(reading.recoveryPct). \(band)",
                "Exercise readiness vs your baseline. Strain target today \(reading.targetStrainLowPct)–\(reading.targetStrainPct)."
            )
        case .sleep:
            return (
                reading.sleepScorePct == 0 ? "No sleep window yet for last night." : "Sleep score \(reading.sleepScorePct).",
                reading.support
            )
        case .strain:
            let over = reading.strainPct > reading.targetStrainPct
            return (
                reading.connected
                    ? "Train inside \(reading.targetStrainLowPct)–\(reading.targetStrainPct) today. You’re at \(reading.strainPct == 0 ? 0 : reading.strainPct)."
                    : "Strain target appears after Apple Health checks in.",
                over
                    ? "You’re past the ceiling. Ease off so tomorrow’s recovery can rebound."
                    : "Recovery sets the ceiling. Hit the lane, don’t blow through it."
            )
        case .stress:
            return (
                reading.stressPct == 0 ? "Stress trace is flat — no load samples today." : "24h stress is \(reading.stressPct).",
                "This line is today’s workout and physical-effort load, not a ring. Peak is the number to watch."
            )
        }
    }

    var body: some View {
        let rows = HealthReadingBuilder.focusRows(focus: focus, reading: reading, days: days, workouts: workouts)
        let trace = HealthReadingBuilder.focusTrace(focus: focus, days: days, workouts: workouts)

        VStack(spacing: 0) {
            HStack {
                Button(action: onBack) {
                    NightKicker(text: "← Health")
                }
                .buttonStyle(.plain)
                Spacer()
                NightKicker(text: focus.title, color: color)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 18) {
                        if focus == .stress {
                            HealthSparkline(trace: trace, color: color)
                                .frame(width: 92, height: 54)
                        } else {
                            HealthRingView(
                                title: focus.title,
                                value: ringValue,
                                color: color,
                                targetBand: strainBand,
                                caption: focus == .strain && reading.connected
                                    ? "aim \(reading.targetStrainLowPct)–\(reading.targetStrainPct)"
                                    : nil
                            )
                            .frame(width: 92)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(copy.0)
                                .font(.system(size: 18))
                                .foregroundStyle(Theme.text.opacity(0.92))
                            Text(copy.1)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    VStack(alignment: .leading, spacing: 8) {
                        NightKicker(text: "7-day \(focus.title)", color: color)
                        HealthSparkline(trace: trace, color: color)
                            .frame(height: 56)
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    ForEach(rows) { row in
                        HealthLedgerRowView(row: row)
                    }
                }
                .padding(.bottom, 88)
            }
        }
        .background(Theme.bg)
    }
}

struct HealthRingView: View {
    var title: String
    var value: Int
    var color: Color
    var targetBand: ClosedRange<Int>? = nil
    var caption: String? = nil

    private var fillColor: Color {
        if let targetBand, value > targetBand.upperBound { return Theme.coral }
        return color
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(Theme.fillTrack, lineWidth: 5)
                if let targetBand, targetBand.upperBound > targetBand.lowerBound {
                    Circle()
                        .trim(
                            from: CGFloat(min(100, max(0, targetBand.lowerBound))) / 100,
                            to: CGFloat(min(100, max(0, targetBand.upperBound))) / 100
                        )
                        .stroke(color.opacity(0.28), style: StrokeStyle(lineWidth: 5, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
                Circle()
                    .trim(from: 0, to: CGFloat(min(100, max(0, value))) / 100)
                    .stroke(fillColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value == 0 ? "—" : "\(value)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.text)
            }
            .frame(width: 58, height: 58)
            NightKicker(text: title, color: color)
            Text(caption ?? " ")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .opacity(caption == nil ? 0 : 1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct FoodPieMeter: View {
    var title: String
    var value: Double
    var goal: Double
    var unit: String
    var color: Color

    private var pct: Int {
        guard goal > 0 else { return 0 }
        return Int(((value / goal) * 100).rounded())
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Theme.fillTrack, lineWidth: 9)
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, max(0, goal > 0 ? value / goal : 0))))
                    .stroke(value > goal ? Theme.coral : color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text("\(pct)%")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text("of \(Int(goal))\(unit)")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.dim)
                }
            }
            .frame(width: 86, height: 86)
            Text(title)
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.faint)
            Text("\(Int(value))\(unit)")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

struct EnergyGaugeView: View {
    var value: Double
    var goal: Double

    private var pct: Double {
        guard goal > 0 else { return 0 }
        return min(1.25, max(0, value / goal))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Calories")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("\(Int((pct * 100).rounded()))%")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(pct > 1 ? Theme.coral : Theme.amber)
                Text("of \(Int(goal)) kcal")
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.dim)
            }
            ZStack {
                EnergyArc()
                    .stroke(Theme.fillTrack, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                EnergyArc()
                    .trim(from: 0, to: CGFloat(min(1, pct)))
                    .stroke(
                        AngularGradient(
                            colors: [Theme.lime, Theme.amber, Theme.coral],
                            center: .center,
                            startAngle: .degrees(180),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .animation(.spring(duration: 0.7, bounce: 0.18), value: pct)
                Text(value == 0 ? "—" : "\(Int(value))")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .offset(y: 10)
            }
            .frame(height: 92)
            .padding(.horizontal, 12)
        }
    }
}

private struct EnergyArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.maxY - 6),
            radius: min(rect.width / 2 - 8, rect.height - 10),
            startAngle: .degrees(180),
            endAngle: .degrees(360),
            clockwise: false
        )
        return path
    }
}

struct HealthLedgerRowView: View {
    var row: HealthLedgerRow

    var body: some View {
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
                    HealthSparkline(trace: stress, color: row.color)
                        .frame(height: 28)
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
}

struct HealthBandView: View {
    var geom: HealthBandGeom
    var color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fillTrack)
                Capsule()
                    .fill(color.opacity(0.28))
                    .frame(width: max(6, w * (geom.bandEndPct - geom.bandStartPct) / 100))
                    .offset(x: w * geom.bandStartPct / 100)
                Capsule()
                    .fill(color.opacity(0.7))
                    .frame(width: 2)
                    .offset(x: w * geom.goalPct / 100)
                Circle()
                    .fill(geom.todayPct > geom.bandEndPct ? Theme.coral : color)
                    .frame(width: 8, height: 8)
                    .offset(x: w * min(100, geom.todayPct) / 100 - 4)
            }
        }
        .frame(height: 10)
    }
}

struct HealthSparkline: View {
    var trace: HealthStressTrace
    var color: Color = Theme.lime

    var body: some View {
        Canvas { context, size in
            guard trace.points.first != nil else { return }
            let maxX = max(trace.points.map(\.x).max() ?? 1, 1)
            let maxY: CGFloat = 22
            var path = Path()
            for (i, point) in trace.points.enumerated() {
                let x = (point.x / maxX) * size.width
                let y = (point.y / maxY) * size.height
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(color.opacity(0.9)), lineWidth: 1.2)
        }
        .frame(height: 16)
    }
}
