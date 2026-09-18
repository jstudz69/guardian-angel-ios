import Foundation
import SwiftUI

private let sleepTargetHours = 7.5

struct HealthBandGeom {
    var bandStartPct: Double
    var bandEndPct: Double
    var goalPct: Double
    var todayPct: Double
}

struct HealthStressTrace {
    var points: [CGPoint]
    var peak: CGPoint
    var current: CGPoint
}

struct HealthLedgerRow: Identifiable {
    var id: String
    var name: String
    var valueLabel: String
    var unit: String
    var subLabel: String
    var deltaLabel: String
    var color: Color
    var inRange: Bool
    var highlight: Bool
    var band: HealthBandGeom?
    var stress: HealthStressTrace?
}

enum HealthFocus: String, CaseIterable, Identifiable, Hashable {
    case recovery, sleep, strain, stress
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recovery: "Recovery"
        case .sleep: "Sleep"
        case .strain: "Strain"
        case .stress: "Stress"
        }
    }

    var ringColor: Color {
        switch self {
        case .recovery: Theme.lime
        case .sleep: Theme.ice
        case .strain: Theme.amber
        case .stress: Theme.coral
        }
    }
}

struct HealthReading {
    var connected: Bool
    var strainPct: Int
    var targetStrainPct: Int
    var targetStrainLowPct: Int
    var recoveryPct: Int
    var sleepScorePct: Int
    var energyPct: Int
    var restPct: Int
    var stressPct: Int
    var verdict: String
    var support: String
    var tonight: String
    var rows: [HealthLedgerRow]
}

enum HealthReadingBuilder {
    static func build(days: [HealthDay], workouts: [HealthWorkout], connected: Bool, now: Date = Date()) -> HealthReading {
        let todayKey = dateKey(now)
        let sorted = days.sorted { $0.date > $1.date }
        let todayRow = sorted.first { $0.date == todayKey }
        let vitals = (todayRow?.sleepAsleepMinutes != nil || todayRow?.restingHeartRate != nil) ? todayRow : sorted.first
        let history = sorted.filter { $0.date != (vitals?.date ?? todayKey) }
        let baseline = history.count >= 3 ? history : sorted
        let isConnected = connected || !sorted.isEmpty

        let asleepMin = vitals?.sleepAsleepMinutes
        let inBedMin = vitals?.sleepInBedMinutes
        let sleepHours = asleepMin.map { $0 / 60 }
        let sleepScore = sleepScorePct(asleep: asleepMin, inBed: inBedMin)
        let rhr = vitals?.restingHeartRate
        let hrv = vitals?.hrvSdnnMs
        let rr = vitals?.respiratoryRate
        let spo2 = oxygenPct(vitals?.oxygenSaturation)
        let tempF = wristTempF(vitals)

        let sleepStats = meanStd(baseline.compactMap(\.sleepAsleepMinutes))
        let rhrStats = meanStd(baseline.compactMap(\.restingHeartRate)) ?? rhr.map { ($0, 3) }
        let hrvStats = meanStd(baseline.compactMap(\.hrvSdnnMs)) ?? hrv.map { ($0, max(4, $0 * 0.1)) }
        let rrStats = meanStd(baseline.compactMap(\.respiratoryRate)) ?? rr.map { ($0, 1.2) }
        let spo2Stats = meanStd(baseline.compactMap { oxygenPct($0.oxygenSaturation) }) ?? spo2.map { ($0, 0.6) }
        let tempStats = meanStd(baseline.compactMap(wristTempF)) ?? tempF.map { ($0, 0.3) }

        let strain = strainPct(todayRow ?? vitals, workouts.filter { $0.date == (todayRow?.date ?? todayKey) })
        let recovery = exerciseReadiness(
            sleepScore: sleepScore,
            sleepHours: sleepHours,
            hrv: hrv,
            hrvMean: hrvStats?.0,
            hrvStd: hrvStats?.1,
            rhr: rhr,
            rhrMean: rhrStats?.0,
            rhrStd: rhrStats?.1,
            rr: rr,
            rrMean: rrStats?.0,
            rrStd: rrStats?.1,
            temp: tempF,
            tempMean: tempStats?.0,
            tempStd: tempStats?.1,
            spo2: spo2,
            spo2Mean: spo2Stats?.0,
            todayStrain: strain,
            pastDays: sorted.filter { $0.date != todayKey },
            workouts: workouts
        )
        let energy = recovery
        let sleepNeed = sleepTargetHours * 60
        let sleepOffBand = isOffBand(value: asleepMin, mean: sleepStats?.0 ?? sleepNeed, std: sleepStats?.1 ?? 45)
        let sleepOff = sleepOffBand || (sleepHours ?? 99) < 6
        let tempOff = isOffBand(value: tempF, mean: tempStats?.0, std: tempStats?.1)
        let targetStrain = targetStrainPct(
            recovery: recovery,
            pastDays: sorted.filter { $0.date != todayKey },
            workouts: workouts,
            sleepHours: sleepHours,
            sleepOff: sleepOffBand,
            tempOff: tempOff,
            hrv: hrv,
            hrvMean: hrvStats?.0,
            rhr: rhr,
            rhrMean: rhrStats?.0
        )
        let targetStrainLow = max(0, min(targetStrain - 8, Int((Double(targetStrain) * 0.75).rounded())))

        var drafts: [(row: HealthLedgerRow, z: Double)] = []

        drafts.append(metricRow(
            id: "sleep",
            name: "Sleep",
            value: asleepMin,
            format: { formatHoursMinutes($0) },
            unit: "",
            mean: sleepStats?.0 ?? sleepNeed,
            std: sleepStats?.1 ?? 45,
            goal: sleepNeed,
            delta: asleepMin.map { formatDurationDelta($0 - sleepNeed) } ?? "—",
            color: Theme.amber,
            emptyBoost: 2
        ))
        drafts.append(metricRow(
            id: "temperature",
            name: "Temperature",
            value: tempF,
            format: { String(format: "%.1f", $0) },
            unit: "°F",
            mean: tempStats?.0,
            std: tempStats?.1,
            goal: tempStats?.0,
            delta: tempDelta(tempF, tempStats?.0, "°F"),
            color: Theme.healthRed
        ))
        drafts.append(metricRow(
            id: "respiratory",
            name: "Respiratory rate",
            value: rr,
            format: { String(format: "%.1f", round1($0)) },
            unit: "rpm",
            mean: rrStats?.0,
            std: rrStats?.1,
            goal: rrStats?.0,
            delta: tempDelta(rr, rrStats?.0, "rpm"),
            color: Theme.healthBlue
        ))
        drafts.append(metricRow(
            id: "rhr",
            name: "Resting heart rate",
            value: rhr,
            format: { String(format: "%.1f", round1($0)) },
            unit: "bpm",
            mean: rhrStats?.0,
            std: rhrStats?.1,
            goal: rhrStats?.0,
            delta: tempDelta(rhr, rhrStats?.0, "bpm"),
            color: Theme.lime
        ))
        drafts.append(metricRow(
            id: "hrv",
            name: "HRV",
            value: hrv,
            format: { String(format: "%.1f", round1($0)) },
            unit: "ms",
            mean: hrvStats?.0,
            std: hrvStats?.1,
            goal: hrvStats?.0,
            delta: tempDelta(hrv, hrvStats?.0, "ms"),
            color: Theme.lime
        ))
        drafts.append(metricRow(
            id: "spo2",
            name: "Blood oxygen",
            value: spo2,
            format: { String(format: "%.1f", $0) },
            unit: "%",
            mean: spo2Stats?.0,
            std: spo2Stats?.1,
            goal: spo2Stats?.0,
            delta: tempDelta(spo2, spo2Stats?.0, "%"),
            color: Theme.lime
        ))

        let order = ["sleep", "temperature", "respiratory", "rhr", "hrv", "spo2"]
        drafts.sort {
            if $0.z != $1.z { return $0.z > $1.z }
            return (order.firstIndex(of: $0.row.id) ?? 99) < (order.firstIndex(of: $1.row.id) ?? 99)
        }
        var rows = drafts.enumerated().map { index, item -> HealthLedgerRow in
            var row = item.row
            row.highlight = index == 0 && !row.inRange && row.valueLabel != "—"
            return row
        }

        let dayKey = todayRow?.date ?? vitals?.date ?? todayKey
        let dayWorkouts = workouts.filter { $0.date == dayKey }
        let effortVals = dayWorkouts.map { workoutEffortScore($0) * 10 }
        let avgStress = min(100, effortVals.isEmpty
            ? (vitals?.physicalEffort.map { stressFromPhysicalEffort($0) } ?? 22)
            : Int((effortVals.reduce(0, +) / Double(effortVals.count)).rounded()))
        let peakStress = effortVals.max().map { Int(min(100, $0).rounded()) }
        rows.append(
            HealthLedgerRow(
                id: "stress",
                name: "Stress",
                valueLabel: dayWorkouts.isEmpty && vitals?.physicalEffort == nil ? "—" : "\(avgStress)",
                unit: "",
                subLabel: dayWorkouts.isEmpty ? "workouts today" : "24h load",
                deltaLabel: peakStress.map { "Peak \($0)" } ?? "quiet",
                color: Theme.amber,
                inRange: peakStress == nil || peakStress! < 70,
                highlight: false,
                stress: stressTrace(workouts, day: dayKey)
            )
        )

        let copy = buildCopy(
            connected: isConnected,
            recovery: recovery,
            sleepHours: sleepHours,
            sleepOff: sleepOff,
            tempOff: tempOff,
            tempDelta: tempF.flatMap { t in tempStats.map { t - $0.0 } },
            offNames: rows.filter { !$0.inRange && $0.id != "stress" && $0.valueLabel != "—" }.map { $0.name.lowercased() },
            inRangeNames: rows.filter { $0.inRange && $0.id != "stress" && $0.id != "sleep" && $0.valueLabel != "—" }.map {
                switch $0.id {
                case "rhr": return "heart rate"
                case "hrv": return "HRV"
                case "spo2": return "oxygen"
                case "respiratory": return "breathing"
                default: return $0.name.lowercased()
                }
            },
            now: now
        )

        return HealthReading(
            connected: isConnected,
            strainPct: strain,
            targetStrainPct: targetStrain,
            targetStrainLowPct: targetStrainLow,
            recoveryPct: recovery,
            sleepScorePct: sleepScore,
            energyPct: energy,
            restPct: energy,
            stressPct: avgStress,
            verdict: copy.verdict,
            support: copy.support,
            tonight: copy.tonight,
            rows: rows
        )
    }

    static func focusRows(focus: HealthFocus, reading: HealthReading, days: [HealthDay], workouts: [HealthWorkout]) -> [HealthLedgerRow] {
        let sorted = days.sorted { $0.date > $1.date }
        let todayKey = dateKey()
        let todayRow = sorted.first { $0.date == todayKey }
        let vitals = (todayRow?.sleepAsleepMinutes != nil || todayRow?.restingHeartRate != nil) ? todayRow : sorted.first
        let today = focus == .sleep ? vitals : (todayRow ?? vitals)
        switch focus {
        case .recovery:
            return [
                metric(
                    id: "ready",
                    name: "Exercise readiness",
                    value: reading.recoveryPct == 0 ? "—" : "\(reading.recoveryPct)",
                    unit: "",
                    delta: reading.recoveryPct >= 67 ? "ready to train" : reading.recoveryPct >= 34 ? "pace yourself" : "recover",
                    color: Theme.lime,
                    inRange: reading.recoveryPct >= 34
                ),
                reading.rows.first { $0.id == "hrv" },
                reading.rows.first { $0.id == "rhr" },
                reading.rows.first { $0.id == "sleep" },
                reading.rows.first { $0.id == "temperature" },
                reading.rows.first { $0.id == "respiratory" },
                reading.rows.first { $0.id == "spo2" },
            ].compactMap { $0 }
        case .strain:
            return [
                metric(
                    id: "target",
                    name: "Today’s target",
                    value: reading.connected ? "\(reading.targetStrainLowPct)–\(reading.targetStrainPct)" : "—",
                    unit: "",
                    delta: reading.recoveryPct >= 67 ? "room to push" : reading.recoveryPct >= 34 ? "keep it moderate" : "keep it easy",
                    color: Theme.amber,
                    inRange: true,
                    band: HealthBandGeom(
                        bandStartPct: Double(reading.targetStrainLowPct),
                        bandEndPct: Double(reading.targetStrainPct),
                        goalPct: Double(reading.targetStrainPct),
                        todayPct: Double(min(100, reading.strainPct))
                    )
                ),
                metric(
                    id: "used",
                    name: "Strain so far",
                    value: reading.strainPct == 0 ? "—" : "\(reading.strainPct)",
                    unit: "",
                    delta: reading.strainPct > reading.targetStrainPct ? "over target" : "inside target",
                    color: Theme.amber,
                    inRange: reading.strainPct <= reading.targetStrainPct
                ),
                metric(
                    id: "effort",
                    name: "Physical effort",
                    value: today?.physicalEffort.map { String(format: "%.1f", $0) } ?? "—",
                    unit: "",
                    delta: today?.exerciseMinutes.map { "\(Int($0))m move" } ?? "—",
                    color: Theme.amber,
                    inRange: reading.strainPct <= reading.targetStrainPct
                ),
                metric(
                    id: "workouts",
                    name: "Workouts",
                    value: "\(workouts.filter { $0.date == (today?.date ?? "") }.count)",
                    unit: "",
                    delta: today?.activeEnergyKcal.map { "\(Int($0)) kcal" } ?? "—",
                    color: Theme.amber,
                    inRange: true
                ),
            ]
        case .sleep:
            let asleep = today?.sleepAsleepMinutes
            let inBed = today?.sleepInBedMinutes
            let efficiency = asleep != nil && inBed != nil && inBed! > 0 ? Int((asleep! / inBed!) * 100) : nil
            return [
                reading.rows.first { $0.id == "sleep" },
                metric(
                    id: "score",
                    name: "Sleep score",
                    value: reading.sleepScorePct == 0 ? "—" : "\(reading.sleepScorePct)",
                    unit: "",
                    delta: efficiency.map { "\( $0)% efficient" } ?? "—",
                    color: Theme.ice,
                    inRange: reading.sleepScorePct >= 70
                ),
                metric(
                    id: "rem",
                    name: "REM",
                    value: today?.sleepRemMinutes.map { formatHoursMinutes($0) } ?? "—",
                    unit: "",
                    delta: today?.sleepCoreMinutes.map { "core \(formatHoursMinutes($0))" } ?? "—",
                    color: Theme.ice,
                    inRange: (today?.sleepRemMinutes ?? 0) >= 70
                ),
                metric(
                    id: "deep",
                    name: "Deep",
                    value: today?.sleepDeepMinutes.map { formatHoursMinutes($0) } ?? "—",
                    unit: "",
                    delta: today?.sleepAwakeMinutes.map { "awake \(formatHoursMinutes($0))" } ?? "—",
                    color: Theme.ice,
                    inRange: (today?.sleepDeepMinutes ?? 0) >= 45
                ),
            ].compactMap { $0 }
        case .stress:
            return [
                reading.rows.first { $0.id == "stress" },
                metric(
                    id: "load",
                    name: "Strain load",
                    value: reading.strainPct == 0 ? "—" : "\(reading.strainPct)",
                    unit: "",
                    delta: "\(workouts.filter { $0.date == (today?.date ?? "") }.count) workouts",
                    color: Theme.amber,
                    inRange: reading.strainPct <= reading.targetStrainPct
                ),
                metric(
                    id: "effort",
                    name: "Physical effort",
                    value: today?.physicalEffort.map { String(format: "%.1f", $0) } ?? "—",
                    unit: "",
                    delta: today?.activeEnergyKcal.map { "\(Int($0)) kcal" } ?? "—",
                    color: Theme.healthMagenta,
                    inRange: (today?.physicalEffort ?? 0) < 20
                ),
            ].compactMap { $0 }
        }
    }

    static func focusTrace(focus: HealthFocus, days: [HealthDay], workouts: [HealthWorkout]) -> HealthStressTrace {
        let sorted = days.sorted { $0.date < $1.date }.suffix(7)
        var points: [CGPoint] = []
        for (index, day) in sorted.enumerated() {
            let value: CGFloat
            switch focus {
            case .recovery:
                let sleepPart = (day.sleepAsleepMinutes ?? 0) / 60 / sleepTargetHours * 50
                let hrvPart = (day.hrvSdnnMs ?? 0) * 0.6
                let rhrLift = day.restingHeartRate.map { max(0, 90 - $0) } ?? 0
                value = CGFloat(max(4, 20 - min(16, (sleepPart + hrvPart + rhrLift) / 8)))
            case .sleep:
                value = CGFloat(max(4, 20 - min(16, (day.sleepAsleepMinutes ?? 0) / 30)))
            case .strain, .stress:
                let load = (day.exerciseMinutes ?? 0) / 8 + (day.activeEnergyKcal ?? 0) / 80
                value = CGFloat(max(3, 18 - min(16, load)))
            }
            points.append(CGPoint(x: CGFloat(index) / 6 * 600, y: value))
        }
        if points.isEmpty {
            points = (0...6).map { CGPoint(x: CGFloat($0) / 6 * 600, y: 12) }
        }
        let peak = points.min { $0.y < $1.y } ?? points[0]
        return HealthStressTrace(points: points, peak: peak, current: points.last ?? peak)
    }

    private static func metric(
        id: String,
        name: String,
        value: String,
        unit: String,
        delta: String,
        color: Color,
        inRange: Bool,
        band: HealthBandGeom? = nil,
        stress: HealthStressTrace? = nil
    ) -> HealthLedgerRow {
        HealthLedgerRow(
            id: id,
            name: name,
            valueLabel: value,
            unit: unit,
            subLabel: "",
            deltaLabel: delta,
            color: color,
            inRange: inRange,
            highlight: !inRange && value != "—",
            band: band,
            stress: stress
        )
    }

    private static func metricRow(
        id: String,
        name: String,
        value: Double?,
        format: (Double) -> String,
        unit: String,
        mean: Double?,
        std: Double?,
        goal: Double?,
        delta: String,
        color: Color,
        emptyBoost: Double = 0
    ) -> (row: HealthLedgerRow, z: Double) {
        guard let value else {
            return (
                HealthLedgerRow(id: id, name: name, valueLabel: "—", unit: unit, subLabel: "", deltaLabel: "—", color: color, inRange: true, highlight: false, band: nil, stress: nil),
                0
            )
        }
        let meanVal = mean ?? value
        let stdVal = std ?? max(abs(meanVal) * 0.08, 0.01)
        let low = meanVal - stdVal
        let high = meanVal + stdVal
        let inRange = value >= low && value <= high
        let z = stdVal > 0 ? abs(value - meanVal) / stdVal : 0
        return (
            HealthLedgerRow(
                id: id,
                name: name,
                valueLabel: format(value),
                unit: unit,
                subLabel: "",
                deltaLabel: delta,
                color: color,
                inRange: inRange,
                highlight: false,
                band: mapBand(today: value, low: low, high: high, goal: goal ?? meanVal),
                stress: nil
            ),
            inRange ? 0 : z + emptyBoost
        )
    }

    private static func wristTempF(_ day: HealthDay?) -> Double? {
        guard let extras = day?.extras else { return nil }
        let raw = extras["sleepingWristTemperatureC"]
            ?? extras["appleSleepingWristTemperature"]
            ?? extras["wristTemperatureC"]
            ?? extras["sleepingWristTemperature"]
            ?? extras["bodyTemperatureC"]
            ?? extras["bodyTemperatureF"]
        guard let raw else { return nil }
        if raw >= 90 && raw <= 110 { return round1(raw) }
        if abs(raw) <= 5 { return round1((36.5 + raw) * 9 / 5 + 32) }
        if raw >= 30 && raw <= 45 { return round1(raw * 9 / 5 + 32) }
        return nil
    }

    private static func oxygenPct(_ value: Double?) -> Double? {
        guard let value else { return nil }
        return value <= 1 ? round1(value * 100) : round1(value)
    }

    private static func meanStd(_ values: [Double]) -> (Double, Double)? {
        let nums = values.filter(\.isFinite)
        guard !nums.isEmpty else { return nil }
        let mean = nums.reduce(0, +) / Double(nums.count)
        if nums.count == 1 { return (mean, abs(mean) * 0.08 == 0 ? 1 : abs(mean) * 0.08) }
        let variance = nums.reduce(0) { $0 + pow($1 - mean, 2) } / Double(nums.count)
        let std = sqrt(variance)
        return (mean, std > 1e-6 ? std : max(abs(mean) * 0.05, 0.01))
    }

    private static func mapBand(today: Double, low: Double, high: Double, goal: Double) -> HealthBandGeom {
        func clamp(_ n: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, n)) }
        let span = abs(high - low) == 0 ? max(abs(today) * 0.2, 1) : abs(high - low)
        var minV = min(low, goal, today) - span * 0.55
        var maxV = max(high, goal, today) + span * 0.35
        if maxV <= minV { maxV = minV + span }
        let pad = (maxV - minV) * 0.04
        minV -= pad
        maxV += pad
        let pct = { (v: Double) in clamp(((v - minV) / (maxV - minV)) * 100, 1.5, 98.5) }
        var todayPct = pct(today)
        var goalPct = pct(goal)
        if abs(todayPct - goalPct) < 6 {
            goalPct = clamp(todayPct + (goal >= today ? 6 : -6), 3, 97)
        }
        let start = pct(min(low, high))
        let end = pct(max(low, high))
        return HealthBandGeom(bandStartPct: min(start, end - 4), bandEndPct: max(end, start + 4), goalPct: goalPct, todayPct: todayPct)
    }

    private static func clampPct(_ n: Double) -> Int {
        Int(min(100, max(0, n)).rounded())
    }

    /// HealthKit `physicalEffort` is kJ/hr·kg. 1 MET ≈ 4.184 kJ/hr·kg. Map onto the 0–10 load the strain/stress formulas were written for.
    private static func effortScore10(_ physicalEffort: Double?) -> Double {
        guard let physicalEffort, physicalEffort > 0 else { return 0 }
        return min(10, max(0, physicalEffort / 4.184))
    }

    private static func stressFromPhysicalEffort(_ physicalEffort: Double) -> Int {
        clampPct(effortScore10(physicalEffort) * 10)
    }

    /// Workout `effortScore` is 0–10 when present. Missing scores fall back to duration, not a fake 3/10.
    private static func workoutEffortScore(_ workout: HealthWorkout) -> Double {
        if let score = workout.effortScore, score > 0 {
            return min(10, max(0, score > 10 ? score / 10 : score))
        }
        return min(10, max(2, workout.durationMinutes / 12))
    }

    private static func sleepScorePct(asleep: Double?, inBed: Double?) -> Int {
        guard let asleep else { return 0 }
        let duration = min(100, max(0, (asleep / 60 / sleepTargetHours) * 100))
        let efficiency = inBed != nil && inBed! > 0 ? min(100, max(40, (asleep / inBed!) * 100)) : 85
        return clampPct(duration * 0.78 + efficiency * 0.22)
    }

    /// 0–100 exercise readiness. Autonomic state vs personal baseline (WHOOP/Oura/Garmin/Apple Readiness
    /// family), plus Banister/Gabbett acute:chronic load. Apple Health inputs: overnight HRV (SDNN),
    /// resting HR, sleep duration/efficiency, respiratory rate, wrist temperature, SpO2, exercise minutes,
    /// active energy, workout effort. Not a medical diagnosis.
    private static func exerciseReadiness(
        sleepScore: Int,
        sleepHours: Double?,
        hrv: Double?,
        hrvMean: Double?,
        hrvStd: Double?,
        rhr: Double?,
        rhrMean: Double?,
        rhrStd: Double?,
        rr: Double?,
        rrMean: Double?,
        rrStd: Double?,
        temp: Double?,
        tempMean: Double?,
        tempStd: Double?,
        spo2: Double?,
        spo2Mean: Double?,
        todayStrain: Int,
        pastDays: [HealthDay],
        workouts: [HealthWorkout]
    ) -> Int {
        var signals = 0
        var score = 52.0

        if let z = zScore(hrv, mean: hrvMean, std: hrvStd) {
            score += squash(z, scale: 18)
            signals += 1
        }
        if let z = zScore(rhr, mean: rhrMean, std: rhrStd) {
            score += squash(-z, scale: 12)
            signals += 1
        }
        if sleepScore > 0 {
            score += ((Double(sleepScore) - 72) / 28) * 14
            signals += 1
            if let sleepHours, sleepHours < 6 {
                score -= min(10, (6 - sleepHours) * 5)
            }
        }
        if let z = zScore(rr, mean: rrMean, std: rrStd) {
            score += squash(-z, scale: 6)
        }
        if let z = zScore(temp, mean: tempMean, std: tempStd) {
            score += squash(-abs(z), scale: 7)
        }
        if let spo2, let spo2Mean, spo2Mean > 0, spo2 + 0.8 < spo2Mean {
            score -= min(8, (spo2Mean - spo2) * 5)
        }

        let strains = pastDays
            .sorted { $0.date > $1.date }
            .map { day in Double(strainPct(day, workouts.filter { $0.date == day.date })) }
        let acute = Array(strains.prefix(2))
        let chronic = Array(strains.prefix(7))
        if !acute.isEmpty, !chronic.isEmpty {
            let acuteMean = acute.reduce(0, +) / Double(acute.count)
            let chronicMean = max(18, chronic.reduce(0, +) / Double(chronic.count))
            let acwr = acuteMean / chronicMean
            if acwr > 1.25 {
                score -= min(16, (acwr - 1.25) * 22)
            }
        }
        if let yesterday = strains.first, yesterday > 62 {
            score -= 5
        }
        if todayStrain > 40 {
            score -= min(8, Double(todayStrain - 40) / 8)
        }

        guard signals > 0 else { return 0 }
        return clampPct(score)
    }

    private static func zScore(_ value: Double?, mean: Double?, std: Double?) -> Double? {
        guard let value, let mean else { return nil }
        let spread = max(std ?? abs(mean) * 0.1, abs(mean) * 0.04, 0.01)
        return (value - mean) / spread
    }

    private static func squash(_ z: Double, scale: Double) -> Double {
        scale * tanh(z / 1.5)
    }

    private static func strainPct(_ day: HealthDay?, _ workouts: [HealthWorkout]) -> Int {
        let exercise = day?.exerciseMinutes ?? 0
        let energy = day?.activeEnergyKcal ?? 0
        let effort = effortScore10(day?.physicalEffort)
        let workoutLoad = workouts.reduce(0.0) { $0 + min($1.durationMinutes, 120) / 4 }
        return clampPct(exercise * 0.55 + (energy / 12) * 0.35 + effort * 4 + workoutLoad * 0.25)
    }

    /// Ceiling for today's strain: recovery sets capacity, recent load and off-band vitals shrink it.
    private static func targetStrainPct(
        recovery: Int,
        pastDays: [HealthDay],
        workouts: [HealthWorkout],
        sleepHours: Double?,
        sleepOff: Bool,
        tempOff: Bool,
        hrv: Double?,
        hrvMean: Double?,
        rhr: Double?,
        rhrMean: Double?
    ) -> Int {
        var raw = 14 + 0.58 * Double(recovery)
        let strains = pastDays
            .sorted { $0.date > $1.date }
            .map { day in Double(strainPct(day, workouts.filter { $0.date == day.date })) }
        let recent = strains.prefix(2)
        let chronic = strains.prefix(7)
        if !recent.isEmpty, !chronic.isEmpty {
            let recentMean = recent.reduce(0, +) / Double(recent.count)
            let chronicMean = chronic.reduce(0, +) / Double(chronic.count)
            let acwr = recentMean / max(chronicMean, 18)
            if acwr > 0 {
                raw *= min(1, 1.2 / acwr)
            }
        }
        var v = 1.0
        let shortSleep = (sleepHours ?? 99) < 6 || sleepOff
        if shortSleep { v *= 0.7 }
        if let hrv, let hrvMean, hrv < hrvMean { v *= 0.9 }
        if let rhr, let rhrMean, rhr > rhrMean { v *= 0.9 }
        if let yesterday = strains.first, yesterday > 55, recovery < 60 { v *= 0.85 }
        raw *= v
        var target = min(72, max(12, raw))
        if shortSleep { target = min(target, 24) }
        if tempOff { target = min(target, 22) }
        return Int(target.rounded())
    }

    private static func isOffBand(value: Double?, mean: Double?, std: Double?) -> Bool {
        guard let value, let mean else { return false }
        let stdVal = std ?? max(abs(mean) * 0.08, 0.01)
        return value < mean - stdVal || value > mean + stdVal
    }

    private static func stressTrace(_ workouts: [HealthWorkout], day: String) -> HealthStressTrace {
        let todays = workouts.filter { $0.date == day }
        var samples: [CGPoint] = []
        for i in 0 ... 24 {
            var load: CGFloat = 18
            for w in todays {
                let start = ISO8601DateFormatter().date(from: w.startAt) ?? Date()
                let end = ISO8601DateFormatter().date(from: w.endAt) ?? start
                let startH = Calendar.current.component(.hour, from: start)
                let endH = Calendar.current.component(.hour, from: end)
                if i >= startH && i <= endH + 1 {
                    load = min(load, max(2, 18 - CGFloat(w.effortScore ?? 5) * 1.6))
                }
            }
            samples.append(CGPoint(x: CGFloat(i) / 24 * 600, y: load))
        }
        let peak = samples.min { $0.y < $1.y } ?? samples[0]
        return HealthStressTrace(points: samples, peak: peak, current: samples.last ?? peak)
    }

    private static func formatHoursMinutes(_ minutes: Double) -> String {
        let safe = max(0, Int(minutes.rounded()))
        return "\(safe / 60)h \(String(format: "%02d", safe % 60))m"
    }

    private static func formatDurationDelta(_ minutes: Double) -> String {
        let sign = minutes < 0 ? "−" : minutes > 0 ? "+" : ""
        let abs = abs(Int(minutes.rounded()))
        let h = abs / 60
        let m = abs % 60
        return h == 0 ? "\(sign)\(m)m" : "\(sign)\(h)h \(String(format: "%02d", m))m"
    }

    private static func tempDelta(_ value: Double?, _ mean: Double?, _ unit: String) -> String {
        guard let value, let mean else { return "—" }
        let n = round1(value - mean)
        let sign = n < 0 ? "−" : n > 0 ? "+" : ""
        return "\(sign)\(abs(n)) \(unit)"
    }

    private static func round1(_ n: Double) -> Double { (n * 10).rounded() / 10 }

    private static func buildCopy(
        connected: Bool,
        recovery: Int,
        sleepHours: Double?,
        sleepOff: Bool,
        tempOff: Bool,
        tempDelta: Double?,
        offNames: [String],
        inRangeNames: [String],
        now: Date
    ) -> (verdict: String, support: String, tonight: String) {
        if !connected {
            return (
                "Apple Health has not checked in. This screen stays quiet until it does.",
                "Food at the top is only what you logged in the Food tab — not Apple Health.",
                "Allow HealthKit on this iPhone, then come back after a night of sleep."
            )
        }
        let bedtime = Calendar.current.component(.hour, from: now) >= 21 ? "now" : "10:30"
        if recovery > 0, recovery < 34 {
            return (
                "Recovery is \(recovery). Your body is not primed for hard exercise today.",
                "Overnight HRV, resting heart rate, sleep, and recent training load are asking for an easy day.",
                "In bed by \(bedtime). Keep strain well under today’s target."
            )
        }
        if sleepOff, let sleepHours {
            return (
                "You slept \(hoursInWords(sleepHours)). Recovery is \(recovery) — treat hard sessions as optional.",
                inRangeNames.isEmpty ? "The rest of the board is waiting on more nights before a band is real." : "Vitals are quiet — \(join(inRangeNames)) sat inside their normal bands.",
                "In bed by \(bedtime). Nothing else on this screen buys back more tomorrow."
            )
        }
        if tempOff, let tempDelta {
            return (
                "Temperature ran \(tempDelta < 0 ? "−" : "+")\(String(format: "%.1f", abs(tempDelta)))° from your baseline. Keep strain low until it settles.",
                inRangeNames.isEmpty ? "Give the day a quieter shape until overnight temperature is back in range." : "\(join(inRangeNames).capitalized) stayed inside their bands. Treat the day as recovery.",
                "In bed by \(bedtime). Let the extra heat drain overnight."
            )
        }
        if recovery >= 67 {
            return (
                "Recovery is \(recovery). You’re ready to train.",
                inRangeNames.isEmpty ? "Overnight vitals look like they can take a real session." : "\(join(inRangeNames).capitalized) sat inside their normal bands.",
                "Keep tonight ordinary. Same lights-out as yesterday."
            )
        }
        if let name = offNames.first {
            return (
                "\(name.capitalized) is off its band. Hold the day light until it returns to your normal.",
                inRangeNames.isEmpty ? "One reading is not a diagnosis — watch it through tonight." : "\(join(inRangeNames).capitalized) stayed inside their normal bands.",
                "Lights out by \(bedtime). No extra load tonight."
            )
        }
        return (
            "Recovery is \(recovery). Pace the session — enough capacity, not a green light for max strain.",
            inRangeNames.isEmpty ? "Keep tonight ordinary." : "\(join(inRangeNames).capitalized) sat inside their normal bands.",
            "Keep tonight ordinary. Same lights-out as yesterday."
        )
    }

    private static func hoursInWords(_ hours: Double) -> String {
        let total = Int((hours * 60).rounded())
        let h = total / 60
        let m = total % 60
        if hours < 1 { return "\(total) minutes" }
        if m == 0 { return h == 1 ? "one hour" : "\(h) hours" }
        if m >= 40 { return "just under \(h + 1) hours" }
        if m <= 20 { return "just over \(h) hours" }
        return "\(h) and a half hours"
    }

    private static func join(_ names: [String]) -> String {
        if names.count == 1 { return names[0] }
        if names.count == 2 { return "\(names[0]) and \(names[1])" }
        return "\(names.dropLast().joined(separator: ", ")), and \(names.last ?? "")"
    }
}
