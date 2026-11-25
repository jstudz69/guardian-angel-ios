import Foundation

struct StakeCommitment: Hashable, Codable, Equatable {
    var targetKcal: Int
    var stakeCents: Int
    var startsOn: String
    var lockedUntil: String
    var timeZone: String

    static let lockDays = 7
    static let settleCents = 2000
    static let minimumStakeCents = 100
    static let defaultStakeCents = 500
    static let defaultTargetKcal = 500
    /// Stripe US card rate, grossed up so the stake is what remains after 2.9% + $0.30.
    static let stripeRate = 0.029
    static let stripeFixedCents = 30

    enum CodingKeys: String, CodingKey {
        case targetKcal = "target_kcal"
        case stakeCents = "stake_cents"
        case startsOn = "starts_on"
        case lockedUntil = "locked_until"
        case timeZone = "time_zone"
    }

    func isLocked(at now: Date = Date()) -> Bool {
        guard let until = Self.parse(lockedUntil) else { return true }
        return until > now
    }

    var lockLabel: String? {
        guard isLocked(), let until = Self.parse(lockedUntil) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "Locked until \(formatter.string(from: until))"
    }

    static func chargeCents(for stakeCents: Int) -> Int {
        let gross = Double(stakeCents + stripeFixedCents) / (1 - stripeRate)
        return Int(ceil(gross - 1e-9))
    }

    static func resolved(
        enabled: Bool,
        targetKcal: Int,
        stakeCents: Int,
        existing: StakeCommitment?,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> StakeCommitment? {
        let kcal = max(1, targetKcal)
        let cents = max(minimumStakeCents, stakeCents)
        if let existing, existing.isLocked(at: now) {
            return StakeCommitment(
                targetKcal: max(existing.targetKcal, enabled ? kcal : existing.targetKcal),
                stakeCents: max(existing.stakeCents, enabled ? cents : existing.stakeCents),
                startsOn: existing.startsOn,
                lockedUntil: existing.lockedUntil,
                timeZone: existing.timeZone
            )
        }
        guard enabled else { return nil }
        if let existing {
            return StakeCommitment(
                targetKcal: kcal,
                stakeCents: cents,
                startsOn: existing.startsOn,
                lockedUntil: existing.lockedUntil,
                timeZone: existing.timeZone
            )
        }
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let until = calendar.date(byAdding: .day, value: lockDays, to: now) ?? now
        return StakeCommitment(
            targetKcal: kcal,
            stakeCents: cents,
            startsOn: dateKey(start),
            lockedUntil: iso(until),
            timeZone: timeZone.identifier
        )
    }

    static func parse(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        if let date = parser.date(from: value) { return date }
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: value)
    }

    private static func iso(_ date: Date) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        return parser.string(from: date)
    }
}

struct StakeDay: Identifiable, Hashable, Decodable {
    var id: String
    var kind: String
    var refId: String
    var date: String
    var status: String
    var kcal: Double?
    var stakeCents: Int
    var settlementId: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, date, status, kcal
        case refId = "ref_id"
        case stakeCents = "stake_cents"
        case settlementId = "settlement_id"
    }
}

struct StakeSettlement: Identifiable, Hashable, Decodable {
    var id: String
    var stakeCents: Int
    var chargeCents: Int
    var status: String

    enum CodingKeys: String, CodingKey {
        case id, status
        case stakeCents = "stake_cents"
        case chargeCents = "charge_cents"
    }
}

func stakeMoney(_ cents: Int) -> String {
    formatDollars(Double(cents) / 100, cents: true)
}
