import Foundation

struct AuthConfig: Decodable {
    var url: String
    var anonKey: String
}

struct APIHealth: Decodable, Equatable {
    var ok: Bool
    var env: String?
    var plaid: Bool?
    var wellness: Bool?
    var food: Bool?
    var googleCalendar: Bool?
    var healthMetrics: Bool?
    var supabase: Bool?
}

struct FoodSearchHit: Decodable, Identifiable {
    var foodId: String
    var name: String
    var brand: String?
    var servingId: String?
    var servingDescription: String?
    var calories: Double?
    var proteinG: Double?
    var carbsG: Double?
    var fatG: Double?

    var id: String { foodId }
    var displayName: String { brand.map { "\(name) (\($0))" } ?? name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        foodId = c.flexString("foodId", "food_id", "id") ?? ""
        name = c.flexString("name", "food_name") ?? "Food"
        brand = c.flexString("brand", "brand_name")
        servingId = c.flexString("servingId", "serving_id")
        servingDescription = c.flexString("servingDescription", "serving_description", "description")
        calories = c.flexDouble("calories")
        proteinG = c.flexDouble("proteinG", "protein_g", "protein")
        carbsG = c.flexDouble("carbsG", "carbs_g", "carbohydrate")
        fatG = c.flexDouble("fatG", "fat_g", "fat")
    }
}

struct FoodSearchResponse: Decodable {
    var results: [FoodSearchHit]
    var total: Int?

    init(results: [FoodSearchHit], total: Int?) {
        self.results = results
        self.total = total
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        if let rows = try? c.decode([FoodSearchHit].self, forKey: FlexKey("results")) {
            results = rows
        } else if let rows = try? c.decode([FoodSearchHit].self, forKey: FlexKey("foods")) {
            results = rows
        } else if let wrapped = try? c.decode(FoodListWrap.self, forKey: FlexKey("foods")) {
            results = wrapped.rows
        } else {
            results = []
        }
        total = c.flexDouble("total").map { Int($0) } ?? results.count
    }
}

private struct FoodListWrap: Decodable {
    var rows: [FoodSearchHit]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        if let rows = try? c.decode([FoodSearchHit].self, forKey: FlexKey("food")) {
            self.rows = rows
        } else if let one = try? c.decode(FoodSearchHit.self, forKey: FlexKey("food")) {
            self.rows = [one]
        } else {
            self.rows = []
        }
    }
}

enum FoodUnit: String, Identifiable, Hashable {
    case serving
    case gram
    case ounce
    case milliliter
    case fluidOunce
    case cup
    case tablespoon
    case teaspoon
    case piece

    var id: String { rawValue }

    /// Short label stored on the log and shown in the unit row.
    var label: String {
        switch self {
        case .serving: "serving"
        case .gram: "g"
        case .ounce: "oz"
        case .milliliter: "ml"
        case .fluidOunce: "fl oz"
        case .cup: "cup"
        case .tablespoon: "tbsp"
        case .teaspoon: "tsp"
        case .piece: "piece"
        }
    }

    static let customChoices: [FoodUnit] = [.gram, .ounce, .milliliter, .cup, .tablespoon, .teaspoon, .piece, .serving]

    var step: Double {
        switch self {
        case .gram, .milliliter: 10
        case .ounce, .fluidOunce, .serving: 0.5
        case .cup: 0.25
        case .tablespoon, .teaspoon, .piece: 1
        }
    }

    var minimum: Double {
        switch self {
        case .gram, .milliliter: 1
        case .tablespoon, .teaspoon, .piece: 1
        default: 0.25
        }
    }
}

struct FoodServingOption: Decodable, Identifiable {
    var servingId: String
    var description: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var isDefault: Bool?
    var metricAmount: Double?
    var metricUnit: String?
    var numberOfUnits: Double?
    var measurement: String?
    var id: String { servingId }

    init(
        servingId: String,
        description: String,
        calories: Double,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        isDefault: Bool?,
        metricAmount: Double? = nil,
        metricUnit: String? = nil,
        numberOfUnits: Double? = nil,
        measurement: String? = nil
    ) {
        self.servingId = servingId
        self.description = description
        self.calories = calories
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.isDefault = isDefault
        self.metricAmount = metricAmount
        self.metricUnit = metricUnit
        self.numberOfUnits = numberOfUnits
        self.measurement = measurement
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        servingId = c.flexString("servingId", "serving_id", "id") ?? "default"
        description = c.flexString("description", "servingDescription", "serving_description", "serving_description") ?? "1 serving"
        calories = c.flexDouble("calories") ?? 0
        proteinG = c.flexDouble("proteinG", "protein_g", "protein") ?? 0
        carbsG = c.flexDouble("carbsG", "carbs_g", "carbohydrate") ?? 0
        fatG = c.flexDouble("fatG", "fat_g", "fat") ?? 0
        isDefault = c.flexBool("isDefault", "is_default")
        metricAmount = c.flexDouble("metricAmount", "metric_serving_amount", "metricServingAmount")
        metricUnit = c.flexString("metricUnit", "metric_serving_unit", "metricServingUnit")
        numberOfUnits = c.flexDouble("numberOfUnits", "number_of_units")
        measurement = c.flexString("measurement", "measurement_description", "measurementDescription")
    }

    /// Weight of one of these servings, when the record or its label includes one.
    var gramsPerServing: Double? {
        measureAmount(matching: ["g", "gram", "grams"], ounces: true)
    }

    var millilitersPerServing: Double? {
        measureAmount(matching: ["ml", "milliliter", "milliliters"], fluidOunces: true)
    }

    private func measureAmount(matching names: [String], ounces: Bool = false, fluidOunces: Bool = false) -> Double? {
        if let amount = metricAmount, let unit = Self.canonical(metricUnit), names.contains(unit) || (ounces && unit == "oz") || (fluidOunces && unit == "fl oz") {
            return Self.asTarget(amount, unit: unit, ounces: ounces, fluidOunces: fluidOunces)
        }
        if let amount = numberOfUnits, let unit = Self.canonical(measurement), names.contains(unit) || (ounces && unit == "oz") || (fluidOunces && unit == "fl oz") {
            return Self.asTarget(amount, unit: unit, ounces: ounces, fluidOunces: fluidOunces)
        }
        if let parsed = Self.parseMeasure(description) {
            let unit = parsed.unit
            if names.contains(unit) || (ounces && unit == "oz") || (fluidOunces && unit == "fl oz") {
                return Self.asTarget(parsed.amount, unit: unit, ounces: ounces, fluidOunces: fluidOunces)
            }
        }
        return nil
    }

    private static func asTarget(_ amount: Double, unit: String, ounces: Bool, fluidOunces: Bool) -> Double? {
        guard amount > 0 else { return nil }
        if ounces, unit == "oz" { return amount * 28.349523125 }
        if fluidOunces, unit == "fl oz" { return amount * 29.5735295625 }
        return amount
    }

    private static func canonical(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "g", "gram", "grams": return "g"
        case "ml", "milliliter", "milliliters", "millilitre", "millilitres": return "ml"
        case "oz", "ounce", "ounces": return "oz"
        case "fl oz", "floz", "fluid ounce", "fluid ounces": return "fl oz"
        default: return value
        }
    }

    private static func parseMeasure(_ text: String) -> (amount: Double, unit: String)? {
        let source = text.lowercased()
        let patterns = [
            #"\((\d+(?:\.\d+)?)\s*(fl\s*oz|grams|gram|milliliters|milliliter|ml|oz|g)\)"#,
            #"(\d+(?:\.\d+)?)\s*(fl\s*oz|grams|gram|milliliters|milliliter|ml|oz|g)\b"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                  match.numberOfRanges == 3,
                  let amountRange = Range(match.range(at: 1), in: source),
                  let unitRange = Range(match.range(at: 2), in: source),
                  let amount = Double(source[amountRange])
            else { continue }
            let raw = source[unitRange].replacingOccurrences(of: " ", with: "")
            let unit = raw.hasPrefix("fl") ? "fl oz" : (canonical(String(source[unitRange])) ?? "")
            if amount > 0, !unit.isEmpty { return (amount, unit) }
        }
        return nil
    }
}

enum FoodPortion {
    struct Resolved {
        var servingId: String
        var servingDescription: String
        var quantity: Double
        var calories: Double
        var proteinG: Double
        var carbsG: Double
        var fatG: Double

        var totalCalories: Double { calories * quantity }
    }

    static func units(in servings: [FoodServingOption]) -> [FoodUnit] {
        var units: [FoodUnit] = [.serving]
        if anchor(in: servings, grams: true) != nil { units.append(contentsOf: [.gram, .ounce]) }
        if anchor(in: servings, grams: false) != nil { units.append(contentsOf: [.milliliter, .fluidOunce]) }
        return units
    }

    static func resolve(servings: [FoodServingOption], servingId: String?, unit: FoodUnit, amount: Double) -> Resolved? {
        guard amount > 0 else { return nil }
        guard let serving = servings.first(where: { $0.servingId == servingId }) ?? servings.first else { return nil }
        switch unit {
        case .serving:
            return Resolved(
                servingId: serving.servingId,
                servingDescription: serving.description,
                quantity: amount,
                calories: serving.calories,
                proteinG: serving.proteinG,
                carbsG: serving.carbsG,
                fatG: serving.fatG
            )
        case .gram, .ounce:
            guard let anchor = anchor(in: servings, grams: true) else { return nil }
            let perGram = scale(anchor.option, by: 1 / anchor.amount)
            let perUnit = unit == .ounce ? multiply(perGram, by: 28.349523125) : perGram
            return Resolved(
                servingId: anchor.option.servingId,
                servingDescription: unit.label,
                quantity: amount,
                calories: perUnit.calories,
                proteinG: perUnit.protein,
                carbsG: perUnit.carbs,
                fatG: perUnit.fat
            )
        case .milliliter, .fluidOunce:
            guard let anchor = anchor(in: servings, grams: false) else { return nil }
            let perMl = scale(anchor.option, by: 1 / anchor.amount)
            let perUnit = unit == .fluidOunce ? multiply(perMl, by: 29.5735295625) : perMl
            return Resolved(
                servingId: anchor.option.servingId,
                servingDescription: unit.label,
                quantity: amount,
                calories: perUnit.calories,
                proteinG: perUnit.protein,
                carbsG: perUnit.carbs,
                fatG: perUnit.fat
            )
        case .cup, .tablespoon, .teaspoon, .piece:
            return nil
        }
    }

    /// Converts an amount between units of the same food. Returns nil when the weight is unknown.
    static func convert(amount: Double, from: FoodUnit, to: FoodUnit, servings: [FoodServingOption], servingId: String?) -> Double? {
        if from == to { return amount }
        guard let serving = servings.first(where: { $0.servingId == servingId }) ?? servings.first else { return nil }
        let grams = serving.gramsPerServing
        let ml = serving.millilitersPerServing
        func toGrams(_ unit: FoodUnit, _ value: Double) -> Double? {
            switch unit {
            case .serving: return grams.map { $0 * value }
            case .gram: return value
            case .ounce: return value * 28.349523125
            default: return nil
            }
        }
        func toMl(_ unit: FoodUnit, _ value: Double) -> Double? {
            switch unit {
            case .serving: return ml.map { $0 * value }
            case .milliliter: return value
            case .fluidOunce: return value * 29.5735295625
            default: return nil
            }
        }
        if let mass = toGrams(from, amount), let per = toGrams(to, 1), per > 0 { return mass / per }
        if let volume = toMl(from, amount), let per = toMl(to, 1), per > 0 { return volume / per }
        return nil
    }

    private struct Anchor {
        var option: FoodServingOption
        var amount: Double
    }

    private struct Macros {
        var calories: Double
        var protein: Double
        var carbs: Double
        var fat: Double
    }

    private static func anchor(in servings: [FoodServingOption], grams: Bool) -> Anchor? {
        let pairs: [(FoodServingOption, Double)] = servings.compactMap { serving in
            let amount = grams ? serving.gramsPerServing : serving.millilitersPerServing
            guard let amount else { return nil }
            return (serving, amount)
        }
        guard let best = pairs.max(by: { $0.1 < $1.1 }) else { return nil }
        return Anchor(option: best.0, amount: best.1)
    }

    private static func scale(_ serving: FoodServingOption, by factor: Double) -> Macros {
        Macros(
            calories: serving.calories * factor,
            protein: serving.proteinG * factor,
            carbs: serving.carbsG * factor,
            fat: serving.fatG * factor
        )
    }

    private static func multiply(_ macros: Macros, by factor: Double) -> Macros {
        Macros(
            calories: macros.calories * factor,
            protein: macros.protein * factor,
            carbs: macros.carbs * factor,
            fat: macros.fat * factor
        )
    }
}

struct FoodDetail: Decodable {
    var foodId: String
    var name: String
    var brand: String?
    var servings: [FoodServingOption]

    init(foodId: String, name: String, brand: String?, servings: [FoodServingOption]) {
        self.foodId = foodId
        self.name = name
        self.brand = brand
        self.servings = servings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        foodId = c.flexString("foodId", "food_id", "id") ?? ""
        name = c.flexString("name", "food_name") ?? "Food"
        brand = c.flexString("brand", "brand_name")
        servings = Self.decodeServings(c)
    }

    private static func decodeServings(_ c: KeyedDecodingContainer<FlexKey>) -> [FoodServingOption] {
        if let rows = try? c.decode([FoodServingOption].self, forKey: FlexKey("servings")), !rows.isEmpty {
            return rows
        }
        if let wrapped = try? c.decode(ServingWrap.self, forKey: FlexKey("servings")) {
            return wrapped.rows
        }
        return []
    }
}

struct FoodStatus: Decodable {
    var configured: Bool?
    var outboundIp: String?
    var tokenOk: Bool?
    var fatsecretError: String?
    var scope: String?
    var allowlist: FoodAllowlistHint?

    var guidance: String? { allowlist?.guidance }
}

struct FoodAllowlistHint: Decodable {
    var likelyInbound: [String]?
    var likelyOutbound: [String]?
    var outboundIpOnDashboardList: Bool?
    var inboundOnDashboard: Bool?
    var guidance: String?
}

private struct ServingWrap: Decodable {
    var rows: [FoodServingOption]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKey.self)
        if let rows = try? c.decode([FoodServingOption].self, forKey: FlexKey("serving")) {
            self.rows = rows
        } else if let one = try? c.decode(FoodServingOption.self, forKey: FlexKey("serving")) {
            self.rows = [one]
        } else {
            self.rows = []
        }
    }
}

struct HealthToday: Decodable {
    var date: String?
    var steps: Double?
    var activeEnergyKcal: Double?
    var exerciseMinutes: Double?
    var standHours: Double?
    var restingHeartRate: Double?
    var sleepAsleepMinutes: Double?
    var sleepInBedMinutes: Double?
    var hrvSdnnMs: Double?
    var respiratoryRate: Double?
    var oxygenSaturation: Double?
    var sleepStart: String?
    var sleepEnd: String?
}

struct HealthDay: Decodable, Identifiable {
    var date: String
    var steps: Double?
    var activeEnergyKcal: Double?
    var exerciseMinutes: Double?
    var standHours: Double?
    var restingHeartRate: Double?
    var hrvSdnnMs: Double?
    var vo2Max: Double?
    var oxygenSaturation: Double?
    var respiratoryRate: Double?
    var sleepInBedMinutes: Double?
    var sleepAsleepMinutes: Double?
    var sleepRemMinutes: Double?
    var sleepCoreMinutes: Double?
    var sleepDeepMinutes: Double?
    var sleepAwakeMinutes: Double?
    var sleepStart: String?
    var sleepEnd: String?
    var physicalEffort: Double?
    var extras: [String: Double]?
    var uploadedAt: String?
    var id: String { date }
}

struct HealthWorkout: Decodable, Identifiable {
    var id: String
    var date: String
    var activityType: String
    var startAt: String
    var endAt: String
    var durationMinutes: Double
    var activeEnergyKcal: Double?
    var distanceM: Double?
    var effortScore: Double?
}

struct HealthRangeResponse: Decodable {
    var days: [HealthDay]
    var workouts: [HealthWorkout]
}

struct HealthAverages: Decodable {
    var daysWithData: Int?
    var steps: Double?
    var activeEnergyKcal: Double?
    var exerciseMinutes: Double?
    var sleepAsleepHours: Double?
    var restingHeartRate: Double?
}

struct HealthCoachSummary: Decodable {
    var connected: Bool
    var lastUploadedAt: String?
    var daysReporting: Int?
    var today: HealthToday?
    var lastNightSleepHours: Double?
    var avg7: HealthAverages?
    var avg30: HealthAverages?
    var workouts7d: Int?
    var flags: [String]?
}

struct HealthSummaryResponse: Decodable {
    var summary: HealthCoachSummary
}

struct HealthStatusResponse: Decodable {
    var configured: Bool
    var connected: Bool
    var lastUploadedAt: String?
}

struct GoogleAuthStart: Decodable { var authUrl: String }
struct GoogleAuthTokens: Decodable {
    var refreshToken: String
    var email: String?
}

struct APIMessage: Decodable {
    var error: String?
    var ok: Bool?
}

enum APIClientError: LocalizedError {
    case badStatus(Int, String)
    case rateLimited(String, retryAfter: TimeInterval?)
    case invalidURL
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .badStatus(_, let message): message
        case .rateLimited(let message, _): message
        case .invalidURL: "Could not build API URL"
        case .notConfigured: "Sign-in is not configured on the server."
        }
    }
}

private struct APIErrorBody: Decodable {
    var error: String?
    var code: String?
    var retryAfter: Double?
}

struct APIClient {
    var baseURL: URL
    var accessToken: () -> String?
    var refreshAccessToken: (() async -> Void)?

    init(
        baseURL: URL = AppConfig.apiBaseURL,
        accessToken: @escaping () -> String? = { nil },
        refreshAccessToken: (() async -> Void)? = nil
    ) {
        self.baseURL = baseURL
        self.accessToken = accessToken
        self.refreshAccessToken = refreshAccessToken
    }

    func health() async throws -> APIHealth {
        try await get("api/health", authorized: false)
    }

    func authConfig() async throws -> AuthConfig {
        try await get("api/auth-config", authorized: false)
    }

    func searchFoods(_ query: String) async throws -> FoodSearchResponse {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return FoodSearchResponse(results: [], total: 0) }
        let isBarcode = trimmed.allSatisfy(\.isNumber) && trimmed.count >= 8
        var items = [URLQueryItem(name: "q", value: trimmed)]
        if isBarcode {
            items.append(URLQueryItem(name: "barcode", value: trimmed))
        }
        do {
            let search = try await foodGet("api/food/search", query: items) as FoodSearchResponse
            if search.results.isEmpty, isBarcode, let barcode = await barcodeLookup(trimmed) {
                return barcode
            }
            return search
        } catch {
            if isBarcode, let barcode = await barcodeLookup(trimmed) {
                return barcode
            }
            throw error
        }
    }

    private func barcodeLookup(_ code: String) async -> FoodSearchResponse? {
        try? await foodGet("api/food/barcode", query: [URLQueryItem(name: "code", value: code)])
    }

    func foodDetail(_ foodId: String) async throws -> FoodDetail {
        let encoded = foodId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? foodId
        let detail: FoodDetail = try await foodGet("api/food/\(encoded)", query: [])
        if detail.servings.isEmpty {
            throw APIClientError.badStatus(404, "No servings returned for that food.")
        }
        return detail
    }

    func foodStatus() async throws -> FoodStatus {
        try await foodGet("api/food/status", query: [])
    }

    func healthSummary(days: Int = 30) async throws -> HealthCoachSummary {
        let response: HealthSummaryResponse = try await get("api/health-metrics/summary?days=\(days)", authorized: true)
        return response.summary
    }

    func healthStatus() async throws -> HealthStatusResponse {
        try await get("api/health-metrics/status", authorized: true)
    }

    func uploadHealth(_ body: [String: Any]) async throws {
        let _: APIMessage = try await postJSON("api/health-metrics/upload", body: body)
    }

    func healthMetrics(from: String, to: String) async throws -> HealthRangeResponse {
        try await get("api/health-metrics?from=\(from)&to=\(to)", authorized: true)
    }

    func startGoogleCalendar(redirectURI: String, state: String) async throws -> String {
        let data: GoogleAuthStart = try await postJSON(
            "api/google-calendar/start",
            body: ["redirectUri": redirectURI, "state": state]
        )
        return data.authUrl
    }

    func exchangeGoogleCalendar(code: String, redirectURI: String) async throws -> GoogleAuthTokens {
        try await postJSON(
            "api/google-calendar/exchange",
            body: ["code": code, "redirectUri": redirectURI]
        )
    }

    func revokeGoogleCalendar(refreshToken: String) async throws {
        let _: APIMessage = try await postJSON("api/google-calendar/revoke", body: ["refreshToken": refreshToken])
    }

    func listGoogleCalendars(refreshToken: String) async throws -> [GoogleCalendar] {
        let response: GoogleCalendarsResponse = try await postJSON(
            "api/google-calendar/calendars",
            body: ["refreshToken": refreshToken]
        )
        return response.calendars
    }

    func listCalendarEvents(
        refreshToken: String,
        timeMin: String,
        timeMax: String,
        calendarIds: [String]? = nil
    ) async throws -> [CalendarEvent] {
        var body: [String: Any] = [
            "refreshToken": refreshToken,
            "timeMin": timeMin,
            "timeMax": timeMax,
        ]
        if let calendarIds {
            body["calendarIds"] = calendarIds
        }
        let response: CalendarEventsResponse = try await postJSON("api/google-calendar/events", body: body)
        return response.events
    }

    func createCalendarEvent(
        refreshToken: String,
        summary: String,
        start: String,
        end: String,
        description: String? = nil,
        location: String? = nil,
        allDay: Bool = false,
        timeZone: String? = TimeZone.current.identifier,
        calendarId: String? = nil
    ) async throws -> CalendarEvent {
        var body: [String: Any] = [
            "refreshToken": refreshToken,
            "summary": summary,
            "start": start,
            "end": end,
            "allDay": allDay,
        ]
        if let description, !description.isEmpty { body["description"] = description }
        if let location, !location.isEmpty { body["location"] = location }
        if let timeZone, !timeZone.isEmpty { body["timeZone"] = timeZone }
        if let calendarId, !calendarId.isEmpty { body["calendarId"] = calendarId }
        let response: CalendarCreateResponse = try await postJSON("api/google-calendar/events/create", body: body)
        return response.event
    }

    func agentChat(messages: [AgentChatMessage], appSummary: AgentAppSummary) async throws -> AgentChatResponse {
        try await postEncodable("api/agent/chat", body: AgentChatRequest(messages: messages, appSummary: appSummary))
    }

    func createPlaidHostedLink(clientUserId: String) async throws -> PlaidHostedLink {
        try await postJSON(
            "api/plaid/link-token",
            body: [
                "clientUserId": clientUserId,
                "hosted": true,
                "completionRedirectUri": "guardianangel://hosted-link-complete",
            ]
        )
    }

    func plaidLinkSession(linkToken: String) async throws -> PlaidLinkSession {
        try await postJSON("api/plaid/link-session", body: ["link_token": linkToken])
    }

    func exchangePlaidPublicToken(_ publicToken: String) async throws -> PlaidExchange {
        try await postJSON("api/plaid/exchange-public-token", body: ["public_token": publicToken])
    }

    func plaidAccounts(accessToken: String) async throws -> PlaidAccountsResponse {
        try await postJSON("api/plaid/accounts", body: ["access_token": accessToken], timeout: 60)
    }

    func plaidTransactions(accessToken: String) async throws -> PlaidTransactionsResponse {
        try await postJSON("api/plaid/transactions", body: ["access_token": accessToken], timeout: 60)
    }

    func analyzeWellness(snapshot: WellnessSnapshot, previous: WellnessProfile?) async throws -> WellnessProfile {
        let response: WellnessAnalyzeResponse = try await postEncodable(
            "api/wellness/analyze",
            body: WellnessAnalyzeRequest(snapshot: snapshot, previousProfile: previous?.localFallback == true ? nil : previous),
            timeout: 55
        )
        return response.profile
    }

    private func foodGet<T: Decodable>(_ path: String, query: [URLQueryItem]) async throws -> T {
        if query.isEmpty {
            return try await request(try makeURL(path), method: "GET", authorized: true, timeout: 30, snakeCase: false)
        }
        var components = URLComponents(url: try makeURL(path), resolvingAgainstBaseURL: false)
        components?.queryItems = query
        guard let url = components?.url else { throw APIClientError.invalidURL }
        return try await request(url, method: "GET", authorized: true, timeout: 30, snakeCase: false)
    }

    private func makeURL(_ path: String) throws -> URL {
        let root = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(root)/\(path)") else { throw APIClientError.invalidURL }
        return url
    }

    private func get<T: Decodable>(_ path: String, authorized: Bool) async throws -> T {
        try await request(try makeURL(path), method: "GET", authorized: authorized)
    }

    private func postJSON<T: Decodable>(_ path: String, body: [String: Any], timeout: TimeInterval = 15) async throws -> T {
        try await request(try makeURL(path), method: "POST", authorized: true, body: try JSONSerialization.data(withJSONObject: body), timeout: timeout)
    }

    private func postEncodable<Body: Encodable, T: Decodable>(_ path: String, body: Body, timeout: TimeInterval = 15) async throws -> T {
        let encoder = JSONEncoder()
        encoder.outputFormatting = []
        return try await request(try makeURL(path), method: "POST", authorized: true, body: try encoder.encode(body), timeout: timeout, snakeCase: false)
    }

    private func request<T: Decodable>(
        _ url: URL,
        method: String,
        authorized: Bool,
        body: Data? = nil,
        timeout: TimeInterval = 15,
        snakeCase: Bool = true,
        retried: Bool = false
    ) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        if authorized {
            if accessToken() == nil, !retried {
                await refreshAccessToken?()
            }
            if let token = accessToken() {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            } else {
                throw APIClientError.badStatus(401, "Sign in required.")
            }
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let contentType = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
        if let text = String(data: data, encoding: .utf8),
           !contentType.contains("application/json"),
           text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
            throw APIClientError.badStatus(status, "API returned HTML instead of JSON.")
        }
        if !(200 ..< 300).contains(status) {
            let errorBody = try? JSONDecoder().decode(APIErrorBody.self, from: data)
            let message = errorBody?.error
            if status == 401, authorized, !retried, refreshAccessToken != nil {
                await refreshAccessToken?()
                return try await self.request(
                    url,
                    method: method,
                    authorized: authorized,
                    body: body,
                    timeout: timeout,
                    snakeCase: snakeCase,
                    retried: true
                )
            }
            if status == 401 { throw APIClientError.badStatus(401, message ?? "Sign in required.") }
            if status == 429 {
                let headerRetry = (response as? HTTPURLResponse)?
                    .value(forHTTPHeaderField: "Retry-After")
                    .flatMap(Double.init)
                throw APIClientError.rateLimited(
                    message ?? "Too many requests. Try again in a bit.",
                    retryAfter: errorBody?.retryAfter ?? headerRetry
                )
            }
            throw APIClientError.badStatus(status, message ?? "API returned HTTP \(status)")
        }
        let decoder = JSONDecoder()
        if snakeCase {
            decoder.keyDecodingStrategy = .convertFromSnakeCase
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            if snakeCase {
                throw error
            }
            let fallback = JSONDecoder()
            fallback.keyDecodingStrategy = .convertFromSnakeCase
            return try fallback.decode(T.self, from: data)
        }
    }
}

private struct FlexKey: CodingKey, Hashable {
    var stringValue: String
    var intValue: Int?
    init(_ value: String) { stringValue = value; intValue = nil }
    init?(stringValue: String) { self.stringValue = stringValue; intValue = nil }
    init?(intValue: Int) { stringValue = String(intValue); self.intValue = intValue }
}

private extension KeyedDecodingContainer where K == FlexKey {
    func flexString(_ keys: String...) -> String? {
        for key in keys {
            let coding = FlexKey(key)
            if let value = try? decodeIfPresent(String.self, forKey: coding), !value.isEmpty { return value }
            if let value = try? decodeIfPresent(Int.self, forKey: coding) { return String(value) }
            if let value = try? decodeIfPresent(Double.self, forKey: coding) { return String(Int(value)) }
        }
        return nil
    }

    func flexDouble(_ keys: String...) -> Double? {
        for key in keys {
            let coding = FlexKey(key)
            if let value = try? decodeIfPresent(Double.self, forKey: coding) { return value }
            if let value = try? decodeIfPresent(Int.self, forKey: coding) { return Double(value) }
            if let value = try? decodeIfPresent(String.self, forKey: coding), let parsed = Double(value) { return parsed }
        }
        return nil
    }

    func flexBool(_ keys: String...) -> Bool? {
        for key in keys {
            let coding = FlexKey(key)
            if let value = try? decodeIfPresent(Bool.self, forKey: coding) { return value }
            if let value = try? decodeIfPresent(Int.self, forKey: coding) { return value != 0 }
            if let value = try? decodeIfPresent(String.self, forKey: coding) {
                if value == "1" || value.lowercased() == "true" { return true }
                if value == "0" || value.lowercased() == "false" { return false }
            }
        }
        return nil
    }
}

private struct CalendarEventsResponse: Decodable {
    var events: [CalendarEvent]
}

private struct CalendarCreateResponse: Decodable {
    var event: CalendarEvent
}

private struct GoogleCalendarsResponse: Decodable {
    var calendars: [GoogleCalendar]
}
