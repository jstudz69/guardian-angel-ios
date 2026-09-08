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
}

struct FoodSearchResponse: Decodable {
    var results: [FoodSearchHit]
    var total: Int?
}

struct FoodServingOption: Decodable, Identifiable {
    var servingId: String
    var description: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var isDefault: Bool?
    var id: String { servingId }
}

struct FoodDetail: Decodable {
    var foodId: String
    var name: String
    var brand: String?
    var servings: [FoodServingOption]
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
    case invalidURL
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .badStatus(_, let message): message
        case .invalidURL: "Could not build API URL"
        case .notConfigured: "Sign-in is not configured on the server."
        }
    }
}

struct APIClient {
    var baseURL: URL
    var accessToken: () -> String?

    init(baseURL: URL = AppConfig.apiBaseURL, accessToken: @escaping () -> String? = { nil }) {
        self.baseURL = baseURL
        self.accessToken = accessToken
    }

    func health() async throws -> APIHealth {
        try await get("api/health", authorized: false)
    }

    func authConfig() async throws -> AuthConfig {
        try await get("api/auth-config", authorized: false)
    }

    func searchFoods(_ query: String) async throws -> FoodSearchResponse {
        try await get("api/food/search?q=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query)", authorized: true)
    }

    func foodDetail(_ foodId: String) async throws -> FoodDetail {
        try await get("api/food/\(foodId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? foodId)", authorized: true)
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

    func listCalendarEvents(refreshToken: String, timeMin: String, timeMax: String) async throws -> [CalendarEvent] {
        let response: CalendarEventsResponse = try await postJSON(
            "api/google-calendar/events",
            body: ["refreshToken": refreshToken, "timeMin": timeMin, "timeMax": timeMax]
        )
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
        timeZone: String? = TimeZone.current.identifier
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
        try await postJSON("api/plaid/accounts", body: ["access_token": accessToken])
    }

    func plaidTransactions(accessToken: String) async throws -> PlaidTransactionsResponse {
        try await postJSON("api/plaid/transactions", body: ["access_token": accessToken])
    }

    func analyzeWellness(snapshot: WellnessSnapshot, previous: WellnessProfile?) async throws -> WellnessProfile {
        let response: WellnessAnalyzeResponse = try await postEncodable(
            "api/wellness/analyze",
            body: WellnessAnalyzeRequest(snapshot: snapshot, previousProfile: previous)
        )
        return response.profile
    }

    private func makeURL(_ path: String) throws -> URL {
        let root = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(root)/\(path)") else { throw APIClientError.invalidURL }
        return url
    }

    private func get<T: Decodable>(_ path: String, authorized: Bool) async throws -> T {
        try await request(try makeURL(path), method: "GET", authorized: authorized)
    }

    private func postJSON<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        try await request(try makeURL(path), method: "POST", authorized: true, body: try JSONSerialization.data(withJSONObject: body))
    }

    private func postEncodable<Body: Encodable, T: Decodable>(_ path: String, body: Body) async throws -> T {
        let encoder = JSONEncoder()
        encoder.outputFormatting = []
        return try await request(try makeURL(path), method: "POST", authorized: true, body: try encoder.encode(body), snakeCase: false)
    }

    private func request<T: Decodable>(
        _ url: URL,
        method: String,
        authorized: Bool,
        body: Data? = nil,
        snakeCase: Bool = true
    ) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        if authorized, let token = accessToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200 ..< 300).contains(status) {
            let message = (try? JSONDecoder().decode(APIMessage.self, from: data))?.error
            throw APIClientError.badStatus(status, message ?? "API returned HTTP \(status)")
        }
        let decoder = JSONDecoder()
        if snakeCase {
            decoder.keyDecodingStrategy = .convertFromSnakeCase
        }
        return try decoder.decode(T.self, from: data)
    }
}

private struct CalendarEventsResponse: Decodable {
    var events: [CalendarEvent]
}

private struct CalendarCreateResponse: Decodable {
    var event: CalendarEvent
}
