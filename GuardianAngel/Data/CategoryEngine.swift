import Foundation

struct CategoryRule: Identifiable, Hashable, Codable {
    var id: String
    var pattern: String
    var category: String

    func matches(name: String, merchant: String? = nil) -> Bool {
        CategoryEngine.patternMatches(pattern, name: name, merchant: merchant)
    }
}

struct TransactionCategoryOverride: Identifiable, Hashable, Codable {
    var id: String
    var category: String
    var manual: Bool
}

struct CategoryOption: Identifiable, Hashable {
    var id: String
    var label: String
    var isCustom: Bool
    var canDelete: Bool
}

struct RecurringCharge: Identifiable, Hashable {
    var id: String
    var merchant: String
    var amount: Double
    var cadence: String
    var count: Int
    var lastDate: String
    var previousAmount: Double?
    var increase: Double?
    var increasePct: Double?

    var hasIncrease: Bool { (increase ?? 0) > 0 }
}

struct MoneyEvent: Identifiable, Hashable {
    var id: String
    var date: String
    var name: String
    var merchant: String?
    var amount: Double
    var isIncome: Bool
    var storedCategory: String?
    var isPlaid: Bool
}

enum CategoryEngine {
    static func options(custom: [CustomCategory], includeIncome: Bool = false) -> [CategoryOption] {
        let builtins = SpendCategory.allCases
            .filter { includeIncome || $0 != .income }
            .map { CategoryOption(id: $0.rawValue, label: $0.label, isCustom: false, canDelete: false) }
        let extras = custom
            .filter { SpendCategory(rawValue: $0.id) == nil }
            .map { CategoryOption(id: $0.id, label: $0.label, isCustom: true, canDelete: true) }
        return builtins + extras
    }

    static func resolve(
        event: MoneyEvent,
        overrides: [TransactionCategoryOverride],
        rules: [CategoryRule]
    ) -> String {
        if event.isIncome { return SpendCategory.income.rawValue }
        if let override = overrides.first(where: { $0.id == event.id }), override.manual {
            return override.category.isEmpty ? SpendCategory.uncategorized.rawValue : override.category
        }
        if let rule = matchingRule(name: event.name, merchant: event.merchant, rules: rules) {
            return rule.category
        }
        if let override = overrides.first(where: { $0.id == event.id }), !override.category.isEmpty {
            return override.category
        }
        if !event.isPlaid, let stored = event.storedCategory, shouldKeepStored(stored) {
            return stored
        }
        return SpendCategory.uncategorized.rawValue
    }

    static func allocations(
        event: MoneyEvent,
        overrides: [TransactionCategoryOverride],
        rules: [CategoryRule],
        splits: [TransactionSplit]
    ) -> [(category: String, amount: Double)] {
        if let split = splits.first(where: { $0.id == event.id }), !split.allocations.isEmpty {
            return split.allocations
                .filter { $0.amount > 0 }
                .map { ($0.category.isEmpty ? SpendCategory.uncategorized.rawValue : $0.category, $0.amount) }
        }
        return [(resolve(event: event, overrides: overrides, rules: rules), event.amount)]
    }

    static func matchingRule(name: String, merchant: String?, rules: [CategoryRule]) -> CategoryRule? {
        rules.first { $0.matches(name: name, merchant: merchant) }
    }

    static func shouldKeepStored(_ category: String) -> Bool {
        let value = category.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return false }
        if value == SpendCategory.uncategorized.rawValue { return false }
        return true
    }

    static func patternMatches(_ pattern: String, name: String, merchant: String? = nil) -> Bool {
        let raw = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return false }
        let haystacks = [name, merchant ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !haystacks.isEmpty else { return false }
        return haystacks.contains { wildcardMatch(raw, $0) }
    }

    static func wildcardMatch(_ pattern: String, _ text: String) -> Bool {
        let needle = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        let hay = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, !hay.isEmpty else { return false }
        if !needle.contains("*") {
            return hay.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let escaped = NSRegularExpression.escapedPattern(for: needle)
            .replacingOccurrences(of: "\\*", with: ".*")
        guard let regex = try? NSRegularExpression(pattern: "^\(escaped)$", options: [.caseInsensitive]) else {
            return hay.localizedCaseInsensitiveContains(needle.replacingOccurrences(of: "*", with: ""))
        }
        let range = NSRange(hay.startIndex..<hay.endIndex, in: hay)
        return regex.firstMatch(in: hay, options: [], range: range) != nil
    }

    static func detectRecurring(_ events: [MoneyEvent], dismissed: [String] = []) -> [RecurringCharge] {
        let spend = events.filter { !$0.isIncome && $0.amount > 0 }
        let groups = Dictionary(grouping: spend, by: { normalizeMerchant($0.merchant ?? $0.name) })
        var found: [RecurringCharge] = []
        for (key, rows) in groups {
            guard !key.isEmpty, rows.count >= 2 else { continue }
            let sorted = rows.sorted { $0.date < $1.date }
            let intervals = zip(sorted, sorted.dropFirst()).compactMap { prior, next -> Int? in
                daysBetween(prior.date, next.date)
            }
            guard let cadence = inferCadence(intervals) else { continue }
            let amounts = sorted.map(\.amount)
            let typical = median(Array(amounts.dropLast())) ?? median(amounts) ?? sorted.last!.amount
            guard typical > 0 else { continue }
            let similarCount = amounts.filter { abs($0 - typical) / typical <= 0.2 }.count
            guard similarCount >= 2 || amounts.count >= 3 else { continue }
            let last = sorted.last!
            let previous = sorted.dropLast().last?.amount
            let increase = previous.map { last.amount - $0 }
            let increasePct = previous.flatMap { prior in
                prior > 0 ? ((last.amount - prior) / prior) * 100 : nil
            }
            let flaggedIncrease = (increase ?? 0) >= 0.5 && (increasePct ?? 0) >= 3
            found.append(
                RecurringCharge(
                    id: key,
                    merchant: displayMerchant(sorted),
                    amount: last.amount,
                    cadence: cadence,
                    count: sorted.count,
                    lastDate: String(last.date.prefix(10)),
                    previousAmount: previous,
                    increase: flaggedIncrease ? increase : nil,
                    increasePct: flaggedIncrease ? increasePct : nil
                )
            )
        }
        let hidden = Set(dismissed)
        return found.filter { !hidden.contains($0.id) }.sorted {
            if $0.hasIncrease != $1.hasIncrease { return $0.hasIncrease }
            if $0.increase != $1.increase { return ($0.increase ?? 0) > ($1.increase ?? 0) }
            return $0.amount > $1.amount
        }
    }

    private static func normalizeMerchant(_ raw: String) -> String {
        var value = raw.lowercased()
        value = value.replacingOccurrences(of: #"\s+#\d+"#, with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\b(inc|llc|ltd|corp|co|pos|debit|credit|payment|autopay|recurring)\b"#, with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count > 28 { value = String(value.prefix(28)).trimmingCharacters(in: .whitespaces) }
        return value
    }

    private static func displayMerchant(_ rows: [MoneyEvent]) -> String {
        let names = rows.map { $0.merchant?.isEmpty == false ? $0.merchant! : $0.name }
        return names.max(by: { $0.count < $1.count }) ?? rows.first?.name ?? "Subscription"
    }

    private static func inferCadence(_ intervals: [Int]) -> String? {
        let valid = intervals.filter { $0 >= 5 && $0 <= 120 }
        guard valid.count >= 1 else { return nil }
        let mid = median(valid.map(Double.init)) ?? Double(valid[0])
        if mid >= 25 && mid <= 36 { return "Monthly" }
        if mid >= 13 && mid <= 16 { return "Every 2 weeks" }
        if mid >= 6 && mid <= 9 { return "Weekly" }
        if mid >= 85 && mid <= 100 { return "Quarterly" }
        if mid >= 55 && mid <= 70 { return "Every 2 months" }
        return nil
    }

    private static func daysBetween(_ a: String, _ b: String) -> Int? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let start = formatter.date(from: String(a.prefix(10))),
              let end = formatter.date(from: String(b.prefix(10)))
        else { return nil }
        return Calendar.current.dateComponents([.day], from: start, to: end).day
    }

    private static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
        return sorted[mid]
    }
}
