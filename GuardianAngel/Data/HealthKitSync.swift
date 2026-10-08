import Foundation
import HealthKit

enum HealthKitSync {
    static func isAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    static var sampleTypes: [HKSampleType] {
        var types: [HKSampleType] = [
            HKObjectType.quantityType(forIdentifier: .stepCount),
            HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning),
            HKObjectType.quantityType(forIdentifier: .flightsClimbed),
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned),
            HKObjectType.quantityType(forIdentifier: .basalEnergyBurned),
            HKObjectType.quantityType(forIdentifier: .appleExerciseTime),
            HKObjectType.quantityType(forIdentifier: .appleStandTime),
            HKObjectType.quantityType(forIdentifier: .appleMoveTime),
            HKObjectType.quantityType(forIdentifier: .heartRate),
            HKObjectType.quantityType(forIdentifier: .restingHeartRate),
            HKObjectType.quantityType(forIdentifier: .walkingHeartRateAverage),
            HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN),
            HKObjectType.quantityType(forIdentifier: .vo2Max),
            HKObjectType.quantityType(forIdentifier: .oxygenSaturation),
            HKObjectType.quantityType(forIdentifier: .respiratoryRate),
            HKObjectType.quantityType(forIdentifier: .bodyMass),
            HKObjectType.quantityType(forIdentifier: .bodyFatPercentage),
            HKObjectType.quantityType(forIdentifier: .physicalEffort),
            HKObjectType.quantityType(forIdentifier: .timeInDaylight),
            HKObjectType.quantityType(forIdentifier: .appleSleepingWristTemperature),
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
            HKObjectType.categoryType(forIdentifier: .appleStandHour),
            HKObjectType.workoutType(),
        ].compactMap { $0 }
        return types
    }

    static func requestAccess() async throws {
        guard isAvailable() else {
            throw APIClientError.badStatus(400, "Apple Health is not available on this device.")
        }
        try await HKHealthStore().requestAuthorization(toShare: [], read: Set(sampleTypes))
    }

    static func syncLastDays(_ days: Int, api: APIClient) async throws {
        try await requestAccess()
        let store = HKHealthStore()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var payloadDays: [[String: Any]] = []
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for offset in 0 ..< days {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let predicate = HKQuery.predicateForSamples(withStart: day, end: next)
            let night = nightWindow(for: day)
            let nightPredicate = HKQuery.predicateForSamples(withStart: night.start, end: night.end)

            async let steps = sum(store, .stepCount, unit: .count(), predicate: predicate)
            async let distance = sum(store, .distanceWalkingRunning, unit: .meter(), predicate: predicate)
            async let flights = sum(store, .flightsClimbed, unit: .count(), predicate: predicate)
            async let energy = sum(store, .activeEnergyBurned, unit: .kilocalorie(), predicate: predicate)
            async let basal = sum(store, .basalEnergyBurned, unit: .kilocalorie(), predicate: predicate)
            async let exercise = sum(store, .appleExerciseTime, unit: .minute(), predicate: predicate)
            async let standTime = sum(store, .appleStandTime, unit: .minute(), predicate: predicate)
            async let move = sum(store, .appleMoveTime, unit: .minute(), predicate: predicate)
            async let rhr = average(store, .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), predicate: predicate)
            async let walkHr = average(store, .walkingHeartRateAverage, unit: HKUnit.count().unitDivided(by: .minute()), predicate: predicate)
            async let hrv = average(store, .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), predicate: nightPredicate)
            async let vo2 = average(store, .vo2Max, unit: vo2Unit, predicate: predicate)
            async let spo2 = average(store, .oxygenSaturation, unit: .percent(), predicate: nightPredicate)
            async let rr = average(store, .respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), predicate: nightPredicate)
            async let mass = latest(store, .bodyMass, unit: .gramUnit(with: .kilo), predicate: predicate)
            async let fat = latest(store, .bodyFatPercentage, unit: .percent(), predicate: predicate)
            async let effort = average(store, .physicalEffort, unit: effortUnit, predicate: predicate)
            async let daylight = sum(store, .timeInDaylight, unit: .minute(), predicate: predicate)
            async let wrist = average(store, .appleSleepingWristTemperature, unit: .degreeCelsius(), predicate: nightPredicate)
            async let standHrs = standHours(store, start: day, end: next)
            async let sleep = sleepRollup(store, start: night.start, end: night.end)

            let sleepVal = (try? await sleep) ?? [:]
            var row: [String: Any] = [
                "date": dateKey(day),
                "source": "healthkit",
            ]
            if let v = try? await steps { row["steps"] = v }
            if let v = try? await distance { row["distanceWalkingRunningM"] = v }
            if let v = try? await flights { row["flightsClimbed"] = v }
            if let v = try? await energy { row["activeEnergyKcal"] = v }
            if let v = try? await basal { row["basalEnergyKcal"] = v }
            if let v = try? await exercise { row["exerciseMinutes"] = v }
            if let v = try? await standHrs {
                row["standHours"] = v
            } else if let mins = try? await standTime {
                row["standHours"] = mins / 60
            }
            if let v = try? await move { row["moveMinutes"] = v }
            if let v = try? await rhr { row["restingHeartRate"] = v }
            if let v = try? await walkHr { row["walkingHeartRateAvg"] = v }
            if let v = try? await hrv { row["hrvSdnnMs"] = v }
            if let v = try? await vo2 { row["vo2Max"] = v }
            if let v = try? await spo2 { row["oxygenSaturation"] = v <= 1 ? v * 100 : v }
            if let v = try? await rr { row["respiratoryRate"] = v }
            if let v = try? await mass { row["bodyMassKg"] = v }
            if let v = try? await fat { row["bodyFatPct"] = v <= 1 ? v * 100 : v }
            // Server accepts 0...20 kcal/hr·kg (METs). A higher sample must be omitted or the whole upload is rejected.
            if let v = try? await effort, (0 ... 20).contains(v) { row["physicalEffort"] = v }
            if let v = try? await daylight { row["timeInDaylightMinutes"] = v }
            for (key, value) in sleepVal { row[key] = value }
            if let v = try? await wrist {
                row["extras"] = ["sleepingWristTemperatureC": v]
            }
            payloadDays.append(row)
        }

        let rangeStart = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        let workouts = (try? await workouts(store, start: rangeStart, end: calendar.date(byAdding: .day, value: 1, to: today) ?? Date(), iso: iso)) ?? []

        try await api.uploadHealth([
            "days": payloadDays,
            "workouts": workouts,
            "replaceWorkoutsFrom": dateKey(rangeStart),
            "replaceWorkoutsTo": dateKey(today),
            "sync": [
                "platform": "ios",
                "authorizedTypes": sampleTypes.map(\.identifier),
                "mode": "live",
            ],
        ])
    }

    private static var vo2Unit: HKUnit {
        HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
    }

    private static var effortUnit: HKUnit {
        // HealthKit's unit is kcal/(kg·hr). kJ/hr·kg is 4.184× larger and fails the server's 0...20 check.
        HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
    }

    private static func nightWindow(for dayStart: Date) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        return (
            calendar.date(byAdding: .hour, value: -12, to: dayStart) ?? dayStart,
            calendar.date(byAdding: .hour, value: 12, to: dayStart) ?? dayStart
        )
    }

    private static func sum(
        _ store: HKHealthStore,
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        predicate: NSPredicate
    ) async throws -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private static func average(
        _ store: HKHealthStore,
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        predicate: NSPredicate
    ) async throws -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .discreteAverage) { _, stats, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: stats?.averageQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private static func latest(
        _ store: HKHealthStore,
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        predicate: NSPredicate
    ) async throws -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        return try await withCheckedThrowingContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [sort]) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let value = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
                continuation.resume(returning: value)
            }
            store.execute(query)
        }
    }

    private static func standHours(_ store: HKHealthStore, start: Date, end: Date) async throws -> Double? {
        guard let type = HKObjectType.categoryType(forIdentifier: .appleStandHour) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let count = (samples as? [HKCategorySample] ?? []).filter { $0.value == HKCategoryValueAppleStandHour.stood.rawValue }.count
                continuation.resume(returning: count > 0 ? Double(count) : nil)
            }
            store.execute(query)
        }
    }

    private static func mergedMinutes(_ samples: [HKCategorySample], start: Date, end: Date) -> Double {
        var intervals: [(Date, Date)] = samples.compactMap { sample in
            let s = max(sample.startDate, start)
            let e = min(sample.endDate, end)
            guard e > s else { return nil }
            return (s, e)
        }
        intervals.sort { $0.0 < $1.0 }
        guard !intervals.isEmpty else { return 0 }
        var merged: [(Date, Date)] = [intervals[0]]
        for interval in intervals.dropFirst() {
            var last = merged[merged.count - 1]
            if interval.0 <= last.1 {
                last.1 = max(last.1, interval.1)
                merged[merged.count - 1] = last
            } else {
                merged.append(interval)
            }
        }
        return merged.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 60
    }

    private static func sleepRollup(_ store: HKHealthStore, start: Date, end: Date) async throws -> [String: Any] {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let rows = samples as? [HKCategorySample] ?? []
                let remValue = HKCategoryValueSleepAnalysis.asleepREM.rawValue
                let coreValue = HKCategoryValueSleepAnalysis.asleepCore.rawValue
                let deepValue = HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                let unspecifiedValue = HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
                func of(_ value: Int) -> [HKCategorySample] { rows.filter { $0.value == value } }
                let rem = mergedMinutes(of(remValue), start: start, end: end)
                let core = mergedMinutes(of(coreValue), start: start, end: end)
                let deep = mergedMinutes(of(deepValue), start: start, end: end)
                let inBed = mergedMinutes(of(HKCategoryValueSleepAnalysis.inBed.rawValue), start: start, end: end)
                let awake = mergedMinutes(of(HKCategoryValueSleepAnalysis.awake.rawValue), start: start, end: end)
                // Watch stages and iPhone `asleepUnspecified` often cover the same night. Prefer stages.
                let stageSamples = rows.filter { [remValue, coreValue, deepValue].contains($0.value) }
                let asleepSamples = stageSamples.isEmpty ? of(unspecifiedValue) : stageSamples
                let asleep = mergedMinutes(asleepSamples, start: start, end: end)
                var payload: [String: Any] = [:]
                if inBed > 0 { payload["sleepInBedMinutes"] = inBed }
                if asleep > 0 { payload["sleepAsleepMinutes"] = asleep }
                if rem > 0 { payload["sleepRemMinutes"] = rem }
                if core > 0 { payload["sleepCoreMinutes"] = core }
                if deep > 0 { payload["sleepDeepMinutes"] = deep }
                if awake > 0 { payload["sleepAwakeMinutes"] = awake }
                if let first = asleepSamples.min(by: { $0.startDate < $1.startDate }),
                   let last = asleepSamples.max(by: { $0.endDate < $1.endDate })
                {
                    payload["sleepStart"] = ISO8601DateFormatter().string(from: first.startDate)
                    payload["sleepEnd"] = ISO8601DateFormatter().string(from: last.endDate)
                }
                continuation.resume(returning: payload)
            }
            store.execute(query)
        }
    }

    private static func workouts(_ store: HKHealthStore, start: Date, end: Date, iso: ISO8601DateFormatter) async throws -> [[String: Any]] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let rows = (samples as? [HKWorkout] ?? []).map { workout -> [String: Any] in
                    var row: [String: Any] = [
                        "id": workout.uuid.uuidString,
                        "date": dateKey(workout.startDate),
                        "activityType": workoutLabel(workout.workoutActivityType),
                        "startAt": iso.string(from: workout.startDate),
                        "endAt": iso.string(from: workout.endDate),
                        "durationMinutes": workout.duration / 60,
                        "source": workout.sourceRevision.source.name,
                    ]
                    if let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity() {
                        row["activeEnergyKcal"] = energy.doubleValue(for: .kilocalorie())
                    }
                    if let distance = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity() {
                        row["distanceM"] = distance.doubleValue(for: .meter())
                    }
                    return row
                }
                continuation.resume(returning: rows)
            }
            store.execute(query)
        }
    }

    private static func workoutLabel(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "running"
        case .walking: return "walking"
        case .cycling: return "cycling"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "strength"
        case .yoga: return "yoga"
        case .highIntensityIntervalTraining: return "hiit"
        case .swimming: return "swimming"
        case .coreTraining: return "core"
        case .flexibility: return "mobility"
        default: return "workout"
        }
    }
}

final class HealthKitLiveSession {
    private let store = HKHealthStore()
    private var queries: [HKQuery] = []
    private var debounce: Task<Void, Never>?
    private let onChange: @MainActor () async -> Void

    init(onChange: @escaping @MainActor () async -> Void) {
        self.onChange = onChange
    }

    func start() {
        for type in HealthKitSync.sampleTypes {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, _ in
                completion()
                self?.schedule()
            }
            store.execute(query)
            queries.append(query)
            Task {
                try? await store.enableBackgroundDelivery(for: type, frequency: .hourly)
            }
        }
    }

    func stop() {
        debounce?.cancel()
        debounce = nil
        queries.forEach { store.stop($0) }
        queries = []
        for type in HealthKitSync.sampleTypes {
            store.disableBackgroundDelivery(for: type) { _, _ in }
        }
    }

    private func schedule() {
        debounce?.cancel()
        debounce = Task { [onChange] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            await onChange()
        }
    }
}
