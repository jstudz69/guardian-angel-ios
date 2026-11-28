import CoreLocation
import Foundation
import MapKit
import UserNotifications

/// Apple Health reading a stake can be measured against.
enum StakeHealthMetric: String, CaseIterable, Identifiable, Codable {
    case activeEnergy = "active_energy"
    case steps
    case exerciseMinutes = "exercise_minutes"
    case standHours = "stand_hours"
    case sleepHours = "sleep_hours"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .activeEnergy: return "Active calories"
        case .steps: return "Steps"
        case .exerciseMinutes: return "Exercise minutes"
        case .standHours: return "Stand hours"
        case .sleepHours: return "Sleep hours"
        }
    }

    var unit: String {
        switch self {
        case .activeEnergy: return "kcal"
        case .steps: return "steps"
        case .exerciseMinutes: return "min"
        case .standHours: return "hours"
        case .sleepHours: return "hours"
        }
    }

    var presets: [Int] {
        switch self {
        case .activeEnergy: return [300, 500, 750]
        case .steps: return [5_000, 8_000, 10_000]
        case .exerciseMinutes: return [20, 30, 45]
        case .standHours: return [8, 10, 12]
        case .sleepHours: return [7, 8, 9]
        }
    }
}

/// Fields the stake form edits. Saved through `StakeCommitment.resolved`.
struct StakeDraft {
    var enabled = false
    var dollars = "5"
    var metric: StakeHealthMetric = .activeEnergy
    var target = "500"
    var placeOn = false
    var address = ""
    var windowStart = StakeDraft.clock(hour: 17, minute: 0)
    var windowEnd = StakeDraft.clock(hour: 19, minute: 0)
    var wiggleMinutes = 15
    var latitude: Double?
    var longitude: Double?

    static let wiggleChoices = [10, 15, 30, 45]

    static func clock(hour: Int, minute: Int, on day: Date = Date()) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    static func from(_ stake: StakeCommitment?, around time: String? = nil) -> StakeDraft {
        var draft = StakeDraft()
        if let stake {
            let dollars = stake.stakeCents / 100
            draft.enabled = true
            draft.dollars = String(stake.isLocked() ? dollars : max(5, dollars))
            draft.metric = stake.healthMetric
            draft.target = String(stake.targetKcal)
            draft.placeOn = stake.placeEnabled
            draft.address = stake.placeAddress ?? ""
            draft.wiggleMinutes = stake.wiggleMinutes
            draft.latitude = stake.placeLatitude
            draft.longitude = stake.placeLongitude
            if let start = date(fromClock: stake.windowStart) { draft.windowStart = start }
            if let end = date(fromClock: stake.windowEnd) { draft.windowEnd = end }
        } else if let parsed = parsed(time),
                  let start = Calendar.current.date(bySettingHour: parsed.hour, minute: parsed.minute, second: 0, of: Date()) {
            draft.windowStart = start
            draft.windowEnd = Calendar.current.date(byAdding: .hour, value: 2, to: start) ?? start
        }
        return draft
    }

    var cents: Int {
        (Int(dollars.filter(\.isNumber)) ?? 0) * 100
    }

    var targetValue: Int {
        Int(target.filter(\.isNumber)) ?? 0
    }

    func clockString(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Fills a pin for the typed address so the later check does not depend on search.
    mutating func resolvePlace() async {
        guard enabled, placeOn else { return }
        guard let coordinate = await StakePlace.coordinate(for: address) else { return }
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    private static func date(fromClock raw: String?) -> Date? {
        guard let parsed = parsed(raw) else { return nil }
        return Calendar.current.date(bySettingHour: parsed.hour, minute: parsed.minute, second: 0, of: Date())
    }

    private static func parsed(_ raw: String?) -> (hour: Int, minute: Int)? {
        guard let raw else { return nil }
        let parts = raw.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0 ... 23).contains(hour), (0 ... 59).contains(minute) else { return nil }
        return (hour, minute)
    }
}

struct StakeCommitment: Hashable, Codable, Equatable {
    var targetKcal: Int
    var stakeCents: Int
    var startsOn: String
    var lockedUntil: String
    var timeZone: String
    /// Which Apple Health reading `targetKcal` counts. Older stakes are active calories.
    var metric: String = StakeHealthMetric.activeEnergy.rawValue
    var placeEnabled: Bool = false
    var placeAddress: String?
    var placeLatitude: Double?
    var placeLongitude: Double?
    /// `HH:mm` in `timeZone`. The check runs from start minus wiggle through end plus wiggle.
    var windowStart: String?
    var windowEnd: String?
    var wiggleMinutes: Int = 15

    static let lockDays = 7
    static let settleCents = 2000
    static let minimumStakeCents = 500
    static let defaultStakeCents = 500
    static let defaultTargetKcal = 500
    /// Match radius for a place check. Wide enough for a gym plus a rough GPS fix.
    static let placeRadiusMeters: CLLocationDistance = 300
    /// Stripe US card rate, grossed up so the stake is what remains after 2.9% + $0.30.
    static let stripeRate = 0.029
    static let stripeFixedCents = 30

    var healthMetric: StakeHealthMetric {
        StakeHealthMetric(rawValue: metric) ?? .activeEnergy
    }

    var proofLine: String {
        let metric = healthMetric
        var parts = ["\(formattedTarget) \(metric.unit)"]
        if placeEnabled {
            let window = [windowStart, windowEnd].compactMap { $0 }.joined(separator: "–")
            if let placeAddress, !placeAddress.isEmpty {
                parts.append(window.isEmpty ? placeAddress : "\(window) · \(placeAddress)")
            }
        }
        if let lockLabel { parts.append(lockLabel) }
        return parts.joined(separator: " · ")
    }

    private var formattedTarget: String {
        let number = NumberFormatter()
        number.numberStyle = .decimal
        return number.string(from: NSNumber(value: targetKcal)) ?? String(targetKcal)
    }

    enum CodingKeys: String, CodingKey {
        case targetKcal = "target_kcal"
        case stakeCents = "stake_cents"
        case startsOn = "starts_on"
        case lockedUntil = "locked_until"
        case timeZone = "time_zone"
        case metric
        case placeEnabled = "place_enabled"
        case placeAddress = "place_address"
        case placeLatitude = "place_latitude"
        case placeLongitude = "place_longitude"
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case wiggleMinutes = "wiggle_minutes"
    }

    init(
        targetKcal: Int,
        stakeCents: Int,
        startsOn: String,
        lockedUntil: String,
        timeZone: String,
        metric: String = StakeHealthMetric.activeEnergy.rawValue,
        placeEnabled: Bool = false,
        placeAddress: String? = nil,
        placeLatitude: Double? = nil,
        placeLongitude: Double? = nil,
        windowStart: String? = nil,
        windowEnd: String? = nil,
        wiggleMinutes: Int = 15
    ) {
        self.targetKcal = targetKcal
        self.stakeCents = stakeCents
        self.startsOn = startsOn
        self.lockedUntil = lockedUntil
        self.timeZone = timeZone
        self.metric = metric
        self.placeEnabled = placeEnabled
        self.placeAddress = placeAddress
        self.placeLatitude = placeLatitude
        self.placeLongitude = placeLongitude
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.wiggleMinutes = wiggleMinutes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        targetKcal = try container.decode(Int.self, forKey: .targetKcal)
        stakeCents = try container.decode(Int.self, forKey: .stakeCents)
        startsOn = try container.decode(String.self, forKey: .startsOn)
        lockedUntil = try container.decode(String.self, forKey: .lockedUntil)
        timeZone = try container.decode(String.self, forKey: .timeZone)
        metric = try container.decodeIfPresent(String.self, forKey: .metric) ?? StakeHealthMetric.activeEnergy.rawValue
        placeEnabled = try container.decodeIfPresent(Bool.self, forKey: .placeEnabled) ?? false
        placeAddress = try container.decodeIfPresent(String.self, forKey: .placeAddress)
        placeLatitude = try container.decodeIfPresent(Double.self, forKey: .placeLatitude)
        placeLongitude = try container.decodeIfPresent(Double.self, forKey: .placeLongitude)
        windowStart = try container.decodeIfPresent(String.self, forKey: .windowStart)
        windowEnd = try container.decodeIfPresent(String.self, forKey: .windowEnd)
        wiggleMinutes = try container.decodeIfPresent(Int.self, forKey: .wiggleMinutes) ?? 15
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(targetKcal, forKey: .targetKcal)
        try container.encode(stakeCents, forKey: .stakeCents)
        try container.encode(startsOn, forKey: .startsOn)
        try container.encode(lockedUntil, forKey: .lockedUntil)
        try container.encode(timeZone, forKey: .timeZone)
        try container.encode(metric, forKey: .metric)
        try container.encode(placeEnabled, forKey: .placeEnabled)
        try container.encodeIfPresent(placeAddress, forKey: .placeAddress)
        try container.encodeIfPresent(placeLatitude, forKey: .placeLatitude)
        try container.encodeIfPresent(placeLongitude, forKey: .placeLongitude)
        try container.encodeIfPresent(windowStart, forKey: .windowStart)
        try container.encodeIfPresent(windowEnd, forKey: .windowEnd)
        try container.encode(wiggleMinutes, forKey: .wiggleMinutes)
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

    /// Builds the stake to save.
    /// A new stake locks for seven days. While locked, the target and the
    /// amount can only go up, and the health metric and place check stay as signed.
    /// A locked amount under $5 is left alone. New and unlocked stakes use the $5 floor.
    static func resolved(
        draft: StakeDraft,
        existing: StakeCommitment?,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> StakeCommitment? {
        let metric = draft.metric
        let fallback = metric.presets.dropFirst().first ?? metric.presets[0]
        let target = max(1, draft.targetValue == 0 ? fallback : draft.targetValue)
        return resolved(
            enabled: draft.enabled,
            targetKcal: target,
            stakeCents: draft.cents,
            existing: existing,
            metric: metric.rawValue,
            placeEnabled: draft.placeOn,
            placeAddress: draft.address,
            placeLatitude: draft.latitude,
            placeLongitude: draft.longitude,
            windowStart: draft.clockString(draft.windowStart),
            windowEnd: draft.clockString(draft.windowEnd),
            wiggleMinutes: draft.wiggleMinutes,
            now: now,
            timeZone: timeZone
        )
    }

    /// Keeps proof fields when the store saves a stake the editor already built.
    static func preserved(incoming: StakeCommitment?, existing: StakeCommitment?) -> StakeCommitment? {
        resolved(
            enabled: incoming != nil,
            targetKcal: incoming?.targetKcal ?? existing?.targetKcal ?? defaultTargetKcal,
            stakeCents: incoming?.stakeCents ?? existing?.stakeCents ?? defaultStakeCents,
            existing: existing,
            metric: incoming?.metric ?? existing?.metric ?? StakeHealthMetric.activeEnergy.rawValue,
            placeEnabled: incoming?.placeEnabled ?? false,
            placeAddress: incoming?.placeAddress,
            placeLatitude: incoming?.placeLatitude,
            placeLongitude: incoming?.placeLongitude,
            windowStart: incoming?.windowStart,
            windowEnd: incoming?.windowEnd,
            wiggleMinutes: incoming?.wiggleMinutes ?? existing?.wiggleMinutes ?? 15
        )
    }

    static func resolved(
        enabled: Bool,
        targetKcal: Int,
        stakeCents: Int,
        existing: StakeCommitment?,
        metric: String = StakeHealthMetric.activeEnergy.rawValue,
        placeEnabled: Bool = false,
        placeAddress: String? = nil,
        placeLatitude: Double? = nil,
        placeLongitude: Double? = nil,
        windowStart: String? = nil,
        windowEnd: String? = nil,
        wiggleMinutes: Int = 15,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> StakeCommitment? {
        let kcal = max(1, targetKcal)
        let entered = max(0, stakeCents)
        if let existing, existing.isLocked(at: now) {
            return StakeCommitment(
                targetKcal: max(existing.targetKcal, enabled ? kcal : existing.targetKcal),
                stakeCents: max(existing.stakeCents, enabled ? entered : existing.stakeCents),
                startsOn: existing.startsOn,
                lockedUntil: existing.lockedUntil,
                timeZone: existing.timeZone,
                metric: existing.metric,
                placeEnabled: existing.placeEnabled,
                placeAddress: existing.placeAddress,
                placeLatitude: existing.placeLatitude,
                placeLongitude: existing.placeLongitude,
                windowStart: existing.windowStart,
                windowEnd: existing.windowEnd,
                wiggleMinutes: existing.wiggleMinutes
            )
        }
        guard enabled else { return nil }
        let address = placeAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let place = placeEnabled && !address.isEmpty
        let wiggle = min(120, max(0, wiggleMinutes))
        if let existing {
            return StakeCommitment(
                targetKcal: kcal,
                stakeCents: max(minimumStakeCents, entered),
                startsOn: existing.startsOn,
                lockedUntil: existing.lockedUntil,
                timeZone: existing.timeZone,
                metric: metric,
                placeEnabled: place,
                placeAddress: place ? address : nil,
                placeLatitude: place ? placeLatitude : nil,
                placeLongitude: place ? placeLongitude : nil,
                windowStart: place ? windowStart : nil,
                windowEnd: place ? windowEnd : nil,
                wiggleMinutes: wiggle
            )
        }
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let until = calendar.date(byAdding: .day, value: lockDays, to: now) ?? now
        return StakeCommitment(
            targetKcal: kcal,
            stakeCents: max(minimumStakeCents, entered),
            startsOn: dateKey(start),
            lockedUntil: iso(until),
            timeZone: timeZone.identifier,
            metric: metric,
            placeEnabled: place,
            placeAddress: place ? address : nil,
            placeLatitude: place ? placeLatitude : nil,
            placeLongitude: place ? placeLongitude : nil,
            windowStart: place ? windowStart : nil,
            windowEnd: place ? windowEnd : nil,
            wiggleMinutes: wiggle
        )
    }

    struct PlaceWindow {
        var day: String
        var start: Date
        var end: Date
    }

    /// Yesterday's window and today's, so a check just after midnight still closes the night before.
    func placeWindows(around now: Date, calendar: Calendar = .current) -> [PlaceWindow] {
        guard placeEnabled else { return [] }
        return Self.windows(start: windowStart, end: windowEnd, wiggleMinutes: wiggleMinutes, around: now, calendar: calendar)
    }

    /// Yesterday's window and today's, widened by `wiggleMinutes` on each side.
    static func windows(
        start windowStart: String?,
        end windowEnd: String?,
        wiggleMinutes: Int,
        around now: Date,
        calendar: Calendar = .current
    ) -> [PlaceWindow] {
        guard let startClock = clockMinutes(windowStart), let endClock = clockMinutes(windowEnd) else { return [] }
        let days = [calendar.date(byAdding: .day, value: -1, to: now), now].compactMap { $0 }
        return days.compactMap { day in
            guard let start = calendar.date(bySettingHour: startClock / 60, minute: startClock % 60, second: 0, of: day) else { return nil }
            var end = calendar.date(bySettingHour: endClock / 60, minute: endClock % 60, second: 0, of: day) ?? start
            if end <= start {
                end = calendar.date(byAdding: .day, value: 1, to: end) ?? end
            }
            return PlaceWindow(
                day: dateKey(day),
                start: start.addingTimeInterval(TimeInterval(-wiggleMinutes * 60)),
                end: end.addingTimeInterval(TimeInterval(wiggleMinutes * 60))
            )
        }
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

    private static func clockMinutes(_ clock: String?) -> Int? {
        guard let clock else { return nil }
        let parts = clock.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        return hour * 60 + minute
    }
}

/// An address and a clock window, shared by stake place checks and verification.
struct TimedPlace {
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var windowStart: String?
    var windowEnd: String?
    var wiggleMinutes: Int

    func windows(around now: Date, calendar: Calendar = .current) -> [StakeCommitment.PlaceWindow] {
        StakeCommitment.windows(
            start: windowStart,
            end: windowEnd,
            wiggleMinutes: wiggleMinutes,
            around: now,
            calendar: calendar
        )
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

enum StakePlace {
    private static let cacheKey = "ga.stakePlacePins"

    static func coordinate(for address: String) async -> CLLocationCoordinate2D? {
        let query = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3 else { return nil }
        let key = query.lowercased()
        if let cached = cached(key) { return cached }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let coordinate = item.placemark.coordinate
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        store(coordinate, for: key)
        return coordinate
    }

    private static func cached(_ key: String) -> CLLocationCoordinate2D? {
        guard let raw = UserDefaults.standard.dictionary(forKey: cacheKey)?[key] as? String else { return nil }
        let parts = raw.split(separator: ",")
        guard parts.count == 2, let lat = Double(parts[0]), let lng = Double(parts[1]) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    private static func store(_ coordinate: CLLocationCoordinate2D, for key: String) {
        var cache = UserDefaults.standard.dictionary(forKey: cacheKey) ?? [:]
        cache[key] = "\(coordinate.latitude),\(coordinate.longitude)"
        UserDefaults.standard.set(cache, forKey: cacheKey)
    }
}

struct StakeCheckNote: Codable, Equatable {
    var health: String?
    /// True once the phone saw the place. False after the window closed without a sighting.
    var placeHit: Bool?
    var place: String?
}

struct VerificationHit: Equatable {
    var kind: String
    var id: String
    var day: String
}

/// On-device reading of a stake's health metric and place window.
/// Place checks run only while Trellis is open. They are not stake_days.
@MainActor
@Observable
final class StakeWatch {
    static let shared = StakeWatch()

    private static let storeKey = "ga.stakeChecks.v1"
    private(set) var notes: [String: StakeCheckNote] = [:]

    private init() {
        guard let data = UserDefaults.standard.data(forKey: Self.storeKey),
              let decoded = try? JSONDecoder().decode([String: StakeCheckNote].self, from: data) else { return }
        notes = decoded
    }

    func note(kind: String, id: String, on day: String = dateKey(), verify: Bool = false) -> StakeCheckNote? {
        notes[Self.key(kind, id, day, verify: verify)]
    }

    /// Reads health and place windows. Returns location verifications that were just seen, so the caller can check those days off.
    func evaluate(data: AppData, days: [HealthDay]) async -> [VerificationHit] {
        let now = Date()
        let today = dateKey(now)
        let healthDay = days.first { $0.date == today }
        let watched = Self.items(in: data)
        for item in watched {
            guard item.due(on: today) else {
                notes.removeValue(forKey: Self.key(item.kind, item.id, today))
                continue
            }
            if let healthDay {
                recordHealth(item, day: healthDay, on: today)
            }
        }
        let proofs = Self.proofItems(in: data)
        let stakeNeeds = watched.contains { item in
            item.stake.placeWindows(around: now).contains {
                item.due(on: $0.day) && now >= $0.start && now <= $0.end && notes[Self.key(item.kind, item.id, $0.day)]?.placeHit != true
            }
        }
        let proofNeeds = proofs.contains { item in
            item.place.windows(around: now).contains {
                item.due(on: $0.day) && now >= $0.start && now <= $0.end && notes[Self.key(item.kind, item.id, $0.day, verify: true)]?.placeHit != true
            }
        }
        let fix = (stakeNeeds || proofNeeds) ? await TravelOrigin.shared.currentFix() : nil
        for item in watched where item.stake.placeEnabled {
            let place = TimedPlace(
                address: item.stake.placeAddress,
                latitude: item.stake.placeLatitude,
                longitude: item.stake.placeLongitude,
                windowStart: item.stake.windowStart,
                windowEnd: item.stake.windowEnd,
                wiggleMinutes: item.stake.wiggleMinutes
            )
            _ = await record(kind: item.kind, id: item.id, place: place, due: item.due(on:), fix: fix, now: now, verify: false)
        }
        var hits: [VerificationHit] = []
        for item in proofs {
            let daysHit = await record(kind: item.kind, id: item.id, place: item.place, due: item.due(on:), fix: fix, now: now, verify: true)
            for day in daysHit where item.due(on: day) {
                hits.append(VerificationHit(kind: item.kind, id: item.id, day: day))
            }
        }
        persist()
        return hits
    }

    static func reminders(data: AppData, now: Date = Date()) -> [UNNotificationRequest] {
        var requests: [UNNotificationRequest] = []
        for item in items(in: data) where item.stake.placeEnabled && item.due(on: dateKey(now)) {
            let place = TimedPlace(
                address: item.stake.placeAddress,
                latitude: item.stake.placeLatitude,
                longitude: item.stake.placeLongitude,
                windowStart: item.stake.windowStart,
                windowEnd: item.stake.windowEnd,
                wiggleMinutes: item.stake.wiggleMinutes
            )
            if let request = placeReminder(kind: item.kind, id: item.id, place: place, due: item.due(on:), prefix: "place", now: now) {
                requests.append(request)
            }
        }
        for item in proofItems(in: data) {
            if let request = placeReminder(kind: item.kind, id: item.id, place: item.place, due: item.due(on:), prefix: "verify", now: now) {
                requests.append(request)
            }
        }
        return requests
    }

    private static func placeReminder(
        kind: String,
        id: String,
        place: TimedPlace,
        due: (String) -> Bool,
        prefix: String,
        now: Date
    ) -> UNNotificationRequest? {
        guard let window = place.windows(around: now).first(where: { due($0.day) && (dateKey($0.start) == dateKey(now) || $0.day == dateKey(now)) }),
              window.start > now else { return nil }
        let content = UNMutableNotificationContent()
        content.title = "Place check"
        let whereText = place.address ?? "your place"
        content.body = "Open Trellis so it can check whether you are at \(whereText)."
        content.sound = .default
        content.userInfo = ["tab": "habits"]
        content.threadIdentifier = "habits"
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: window.start)
        return UNNotificationRequest(
            identifier: "\(HabitNotificationStore.identifierPrefix)\(prefix).\(kind).\(id).\(window.day)",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        )
    }

    private struct Item {
        var kind: String
        var id: String
        var stake: StakeCommitment
        var pattern: RepeatPattern?
        var weekday: Int?
        var weekdays: [Int]
        var dueDate: String?

        func due(on date: String) -> Bool {
            stakeIsDue(
                on: date,
                startsOn: stake.startsOn,
                pattern: pattern,
                weekdayTarget: weekday,
                weekdays: weekdays,
                dueDate: dueDate
            )
        }
    }

    private static func items(in data: AppData) -> [Item] {
        var items: [Item] = []
        for habit in data.habits {
            if let stake = habit.stake {
                items.append(Item(
                    kind: "routine",
                    id: habit.id,
                    stake: stake,
                    pattern: habit.repeat,
                    weekday: habit.repeatWeekday,
                    weekdays: habit.repeatWeekdays,
                    dueDate: nil
                ))
            }
        }
        for activity in data.activities {
            if let stake = activity.stake {
                items.append(Item(
                    kind: "activity",
                    id: activity.id,
                    stake: stake,
                    pattern: activity.repeat,
                    weekday: activity.repeatWeekday,
                    weekdays: activity.repeatWeekdays,
                    dueDate: activity.dueDate
                ))
            }
        }
        for goal in data.goals {
            if let stake = goal.stake {
                items.append(Item(
                    kind: "goal",
                    id: goal.id,
                    stake: stake,
                    pattern: nil,
                    weekday: nil,
                    weekdays: [],
                    dueDate: nil
                ))
            }
        }
        return items
    }

    private struct ProofItem {
        var kind: String
        var id: String
        var place: TimedPlace
        var pattern: RepeatPattern
        var weekday: Int?
        var weekdays: [Int]
        var dueDate: String?

        func due(on date: String) -> Bool {
            matchesSchedule(
                repeat: pattern,
                date: date,
                weekdayTarget: weekday,
                weekdays: weekdays,
                dueDate: dueDate
            )
        }
    }

    private static func proofItems(in data: AppData) -> [ProofItem] {
        var items: [ProofItem] = []
        for habit in data.habits {
            guard let place = habit.verification?.timedPlace else { continue }
            items.append(ProofItem(
                kind: "routine",
                id: habit.id,
                place: place,
                pattern: habit.repeat,
                weekday: habit.repeatWeekday,
                weekdays: habit.repeatWeekdays,
                dueDate: nil
            ))
        }
        for activity in data.activities {
            guard let place = activity.verification?.timedPlace else { continue }
            items.append(ProofItem(
                kind: "activity",
                id: activity.id,
                place: place,
                pattern: activity.repeat,
                weekday: activity.repeatWeekday,
                weekdays: activity.repeatWeekdays,
                dueDate: activity.dueDate
            ))
        }
        return items
    }

    private func recordHealth(_ item: Item, day: HealthDay, on date: String) {
        let metric = item.stake.healthMetric
        guard let value = reading(day, metric) else { return }
        let met = value + 0.05 >= Double(item.stake.targetKcal)
        let shown = formatted(value, metric)
        let target = formatted(Double(item.stake.targetKcal), metric)
        var note = notes[Self.key(item.kind, item.id, date)] ?? StakeCheckNote()
        note.health = met ? "Met · \(shown) \(metric.unit)" : "\(shown) / \(target) \(metric.unit)"
        notes[Self.key(item.kind, item.id, date)] = note
    }

    /// Days where the phone was newly seen at the place during the window.
    private func record(
        kind: String,
        id: String,
        place: TimedPlace,
        due: (String) -> Bool,
        fix: CLLocation?,
        now: Date,
        verify: Bool
    ) async -> [String] {
        var coordinate: CLLocationCoordinate2D?
        if let latitude = place.latitude, let longitude = place.longitude {
            coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        } else if let address = place.address {
            coordinate = await StakePlace.coordinate(for: address)
        }
        let placeName = place.address?.split(separator: ",").first.map(String.init) ?? "that place"
        var hits: [String] = []
        for window in place.windows(around: now) where due(window.day) {
            let key = Self.key(kind, id, window.day, verify: verify)
            var note = notes[key] ?? StakeCheckNote()
            if note.placeHit == true { continue }
            if now >= window.start && now <= window.end {
                guard let coordinate else {
                    note.place = "Couldn't place \(placeName) on the map."
                    notes[key] = note
                    continue
                }
                guard let fix else {
                    note.place = "Location is off, so this check did not run."
                    notes[key] = note
                    continue
                }
                let there = fix.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) <= StakeCommitment.placeRadiusMeters
                if there {
                    note.placeHit = true
                    note.place = "Seen at \(placeName) at \(Self.clock.string(from: now))."
                    hits.append(window.day)
                } else {
                    note.place = "Not at \(placeName) yet."
                }
                notes[key] = note
            } else if now > window.end {
                note.placeHit = false
                if note.place == "Not at \(placeName) yet." {
                    note.place = "Not seen at \(placeName)."
                } else if note.place == nil {
                    note.place = "Not checked. Trellis has to be open during the window."
                }
                notes[key] = note
            }
        }
        return hits
    }

    private func reading(_ day: HealthDay, _ metric: StakeHealthMetric) -> Double? {
        switch metric {
        case .activeEnergy: return day.activeEnergyKcal
        case .steps: return day.steps
        case .exerciseMinutes: return day.exerciseMinutes
        case .standHours: return day.standHours
        case .sleepHours: return day.sleepAsleepMinutes.map { $0 / 60 }
        }
    }

    private func formatted(_ value: Double, _ metric: StakeHealthMetric) -> String {
        switch metric {
        case .sleepHours, .standHours:
            return String(format: value >= 10 ? "%.0f" : "%.1f", value)
        default:
            let number = NumberFormatter()
            number.numberStyle = .decimal
            number.maximumFractionDigits = 0
            return number.string(from: NSNumber(value: value.rounded())) ?? String(Int(value.rounded()))
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(notes) else { return }
        UserDefaults.standard.set(data, forKey: Self.storeKey)
    }

    private static func key(_ kind: String, _ id: String, _ day: String, verify: Bool = false) -> String {
        verify ? "verify|\(kind)|\(id)|\(day)" : "\(kind)|\(id)|\(day)"
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter
    }()
}
