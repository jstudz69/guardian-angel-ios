import Foundation
import AuthenticationServices
import UIKit

@MainActor
@Observable
final class CalendarStore {
    var email: String?
    var events: [CalendarEvent] = []
    var isConnecting = false
    var isLoadingEvents = false
    var lastError: String?

    var isConnected: Bool { refreshToken != nil }

    var token: String? { refreshToken }

    var todayEvents: [CalendarEvent] {
        events.filter { String($0.start.prefix(10)) == dateKey() }
    }

    private var refreshToken: String? {
        get { UserDefaults.standard.string(forKey: "ga.google.refresh") }
        set { UserDefaults.standard.set(newValue, forKey: "ga.google.refresh") }
    }

    private var storedEmail: String? {
        get { UserDefaults.standard.string(forKey: "ga.google.email") }
        set { UserDefaults.standard.set(newValue, forKey: "ga.google.email") }
    }

    func restore() {
        email = storedEmail
    }

    func connect(api: APIClient, presenter: ASWebAuthenticationPresentationContextProviding) async {
        isConnecting = true
        lastError = nil
        defer { isConnecting = false }
        do {
            let redirect = "guardianangel://auth/google-calendar"
            let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let authURL = try await api.startGoogleCalendar(redirectURI: redirect, state: state)
            guard let url = URL(string: authURL) else { throw APIClientError.invalidURL }
            let callback = try await webAuth(url: url, presenter: presenter)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let err = items.first(where: { $0.name == "error_description" || $0.name == "error" })?.value {
                throw APIClientError.badStatus(400, err)
            }
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                throw APIClientError.badStatus(400, "Google did not return an authorization code.")
            }
            let tokens = try await api.exchangeGoogleCalendar(code: code, redirectURI: redirect)
            refreshToken = tokens.refreshToken
            storedEmail = tokens.email
            email = tokens.email
            await refreshEvents(api: api)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func disconnect(api: APIClient) async {
        if let token = refreshToken {
            try? await api.revokeGoogleCalendar(refreshToken: token)
        }
        refreshToken = nil
        storedEmail = nil
        email = nil
        events = []
    }

    func refreshEvents(api: APIClient, days: Int = 7) async {
        guard let token = refreshToken else {
            events = []
            return
        }
        isLoadingEvents = true
        defer { isLoadingEvents = false }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
        do {
            events = try await api.listCalendarEvents(
                refreshToken: token,
                timeMin: ISO8601DateFormatter().string(from: start),
                timeMax: ISO8601DateFormatter().string(from: end)
            )
        } catch {
            lastError = error.localizedDescription
        }
    }

    func createEvent(
        api: APIClient,
        summary: String,
        start: String,
        end: String,
        description: String? = nil,
        location: String? = nil,
        allDay: Bool = false,
        timeZone: String? = TimeZone.current.identifier
    ) async throws {
        guard let token = refreshToken else {
            throw APIClientError.badStatus(400, "Connect Google Calendar first")
        }
        let event = try await api.createCalendarEvent(
            refreshToken: token,
            summary: summary,
            start: start,
            end: end,
            description: description,
            location: location,
            allDay: allDay,
            timeZone: timeZone
        )
        events.insert(event, at: 0)
        events.sort { $0.start < $1.start }
    }

    private var authSession: ASWebAuthenticationSession?

    private func webAuth(url: URL, presenter: ASWebAuthenticationPresentationContextProviding) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "guardianangel") { callback, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: APIClientError.badStatus(400, "Calendar sign-in was cancelled."))
                }
            }
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }
    }
}

final class AuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
