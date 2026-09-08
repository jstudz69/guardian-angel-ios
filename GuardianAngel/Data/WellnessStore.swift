import Foundation

@MainActor
@Observable
final class WellnessStore {
    var profile: WellnessProfile?
    var snapshot: WellnessSnapshot?
    var isAnalyzing = false
    var lastError: String?

    private var lastFingerprint: String?
    private var userId: String?

    func attach(userId: String?) {
        self.userId = userId
        profile = loadCached(userId: userId)
        lastFingerprint = profile?.dataFingerprint
    }

    func refresh(
        data: AppData,
        health: HealthCoachSummary?,
        api: APIClient,
        force: Bool = false,
        bankLinked: Bool = false,
        plaidTransactions: [PlaidBankTransaction] = []
    ) async {
        let snap = CoachContext.wellnessSnapshot(
            data: data,
            health: health,
            bankLinked: bankLinked,
            plaidTransactions: plaidTransactions
        )
        snapshot = snap
        guard CoachContext.snapshotHasSignal(snap) else { return }
        if !force, let profile, profile.dataFingerprint == snap.fingerprint, !isStale(profile) {
            return
        }
        if isAnalyzing { return }
        isAnalyzing = true
        lastError = nil
        defer { isAnalyzing = false }
        do {
            let next = try await api.analyzeWellness(snapshot: snap, previous: profile)
            profile = next
            lastFingerprint = next.dataFingerprint
            saveCached(next, userId: userId)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func isStale(_ profile: WellnessProfile) -> Bool {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let updated = formatter.date(from: profile.updatedAt) ?? ISO8601DateFormatter().date(from: profile.updatedAt)
        guard let updated else { return true }
        return Date().timeIntervalSince(updated) > 60 * 60 * 18
    }

    private func cacheKey(_ userId: String?) -> String {
        "ga.wellness.\(userId ?? "guest")"
    }

    private func loadCached(userId: String?) -> WellnessProfile? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(userId)) else { return nil }
        return try? JSONDecoder().decode(WellnessProfile.self, from: data)
    }

    private func saveCached(_ profile: WellnessProfile, userId: String?) {
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: cacheKey(userId))
        }
    }
}
