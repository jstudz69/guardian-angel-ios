import Foundation

@MainActor
@Observable
final class HealthMetricsStore {
    var summary: HealthCoachSummary?
    var days: [HealthDay] = []
    var workouts: [HealthWorkout] = []
    var lastError: String?
    var isLoading = false
    var isUploading = false

    var stakeSyncKey: String {
        days.map { day in
            "\(day.date)=\(day.activeEnergyKcal ?? -1)@\(day.uploadedAt ?? "")"
        }.joined(separator: ";")
    }

    private var api: APIClient?
    private var live: HealthKitLiveSession?
    private var heartbeat: Task<Void, Never>?
    private var lastPush: Date?

    func startLive(api: APIClient) async {
        self.api = api
        guard HealthKitSync.isAvailable() else {
            await refresh(api: api)
            return
        }
        do {
            try await HealthKitSync.requestAccess()
        } catch {
            lastError = error.localizedDescription
            await refresh(api: api)
            return
        }
        if live == nil {
            live = HealthKitLiveSession { [weak self] in
                await self?.push(days: 2)
            }
            live?.start()
            startHeartbeat()
        }
        await push(days: 7, force: true)
    }

    func stopLive() {
        heartbeat?.cancel()
        heartbeat = nil
        live?.stop()
        live = nil
        api = nil
        isUploading = false
    }

    func handleForeground(api: APIClient) async {
        self.api = api
        if live != nil {
            await push(days: 2)
        } else {
            await startLive(api: api)
        }
    }

    func push(days: Int = 7, force: Bool = false) async {
        guard let api else { return }
        if isUploading { return }
        if !force, let lastPush, Date().timeIntervalSince(lastPush) < 30 { return }
        isUploading = true
        lastError = nil
        defer { isUploading = false }
        do {
            try await HealthKitSync.syncLastDays(days, api: api)
            lastPush = Date()
        } catch {
            if !Self.isSessionError(error.localizedDescription) {
                lastError = error.localizedDescription
            }
        }
        await refresh(api: api)
    }

    func refresh(api: APIClient) async {
        isLoading = true
        do {
            async let summaryResult = api.healthSummary()
            async let rangeResult = api.healthMetrics(from: addDays(dateKey(), -29), to: dateKey())
            summary = try await summaryResult
            if let range = try? await rangeResult {
                days = range.days
                workouts = range.workouts
            }
        } catch {
            if !Self.isSessionError(error.localizedDescription) {
                lastError = error.localizedDescription
            }
        }
        isLoading = false
    }

    private static func isSessionError(_ message: String) -> Bool {
        let text = message.lowercased()
        return (text.contains("session") && (text.contains("invalid") || text.contains("expired") || text.contains("missing")))
            || text.contains("jwt")
            || text.contains("sign in required")
            || text.contains("unauthorized")
    }

    private func startHeartbeat() {
        heartbeat?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled else { return }
                await self?.push(days: 2)
            }
        }
    }
}
