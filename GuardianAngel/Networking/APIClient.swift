import Foundation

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

enum APIClientError: LocalizedError {
    case badStatus(Int)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): "API returned HTTP \(code)"
        case .invalidURL: "Could not build API URL"
        }
    }
}

struct APIClient {
    var baseURL: URL

    init(baseURL: URL = AppConfig.apiBaseURL) {
        self.baseURL = baseURL
    }

    func health() async throws -> APIHealth {
        let url = baseURL.appending(path: "api/health")
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            throw APIClientError.badStatus(status)
        }
        return try JSONDecoder().decode(APIHealth.self, from: data)
    }
}
