import Foundation
import HealthKit

enum HealthKitSync {
    static func isAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    static var sampleTypes: [HKSampleType] {
        [
            HKObjectType.quantityType(forIdentifier: .stepCount),
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned),
            HKObjectType.quantityType(forIdentifier: .appleExerciseTime),
            HKObjectType.quantityType(forIdentifier: .restingHeartRate),
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
        ].compactMap { $0 }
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

        for offset in 0 ..< days {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let predicate = HKQuery.predicateForSamples(withStart: day, end: next)

            async let steps = sum(store, .stepCount, unit: .count(), predicate: predicate)
            async let energy = sum(store, .activeEnergyBurned, unit: .kilocalorie(), predicate: predicate)
            async let exercise = sum(store, .appleExerciseTime, unit: .minute(), predicate: predicate)
            async let rhr = average(store, .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), predicate: predicate)
            async let sleep = sleepMinutes(store, start: day, end: next)

            let stepVal = try await steps
            let energyVal = try await energy
            let exerciseVal = try await exercise
            let rhrVal = try await rhr
            let sleepVal = try await sleep

            var row: [String: Any] = [
                "date": dateKey(day),
                "source": "healthkit",
            ]
            if let stepVal { row["steps"] = stepVal }
            if let energyVal { row["activeEnergyKcal"] = energyVal }
            if let exerciseVal { row["exerciseMinutes"] = exerciseVal }
            if let rhrVal { row["restingHeartRate"] = rhrVal }
            if let sleepVal { row["sleepAsleepMinutes"] = sleepVal }
            payloadDays.append(row)
        }

        try await api.uploadHealth([
            "days": payloadDays,
            "sync": [
                "platform": "ios",
                "authorizedTypes": sampleTypes.map(\.identifier),
                "mode": "live",
            ],
        ])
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

    private static func sleepMinutes(_ store: HKHealthStore, start: Date, end: Date) async throws -> Double? {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let minutes = (samples as? [HKCategorySample] ?? [])
                    .filter { $0.value == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
                        || $0.value == HKCategoryValueSleepAnalysis.asleepCore.rawValue
                        || $0.value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                        || $0.value == HKCategoryValueSleepAnalysis.asleepREM.rawValue }
                    .reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
                continuation.resume(returning: minutes > 0 ? minutes : nil)
            }
            store.execute(query)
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
