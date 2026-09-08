import Foundation
import AuthenticationServices
import UIKit

@MainActor
@Observable
final class CalendarStore {
    var email: String?
    var accounts: [GoogleCalendarAccount] = []
    var events: [CalendarEvent] = []
    var calendars: [GoogleCalendar] = []
    var selectedCalendarIds: Set<String> = []
    var writeCalendarId: String?
    var needsCalendarReconnect = false
    var isConnecting = false
    var isLoadingEvents = false
    var lastError: String?

    var isConnected: Bool { !accounts.isEmpty }

    var token: String? { accounts.first?.refreshToken }

    var selectedCalendars: [GoogleCalendar] {
        calendars.filter { selectedCalendarIds.contains($0.id) }
    }

    var writeCalendar: GoogleCalendar? {
        if let writeCalendarId {
            if let match = calendars.first(where: { $0.id == writeCalendarId && $0.canWrite }) { return match }
        }
        return selectedCalendars.first(where: \.canWrite)
            ?? calendars.first(where: \.isPrimary)
            ?? calendars.first(where: \.canWrite)
    }

    var todayEvents: [CalendarEvent] {
        events.filter { $0.localDayKey == dateKey() }
    }

    private var storedAccounts: [GoogleCalendarAccount] {
        get {
            if let data = UserDefaults.standard.data(forKey: "ga.google.accounts"),
               let decoded = try? JSONDecoder().decode([GoogleCalendarAccount].self, from: data),
               !decoded.isEmpty {
                return decoded
            }
            guard let token = UserDefaults.standard.string(forKey: "ga.google.refresh") else { return [] }
            let email = UserDefaults.standard.string(forKey: "ga.google.email")
            return [GoogleCalendarAccount(id: Self.accountId(email: email), refreshToken: token, email: email)]
        }
        set {
            accounts = newValue
            email = Self.combinedEmail(newValue)
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: "ga.google.accounts")
            }
            if let first = newValue.first {
                UserDefaults.standard.set(first.refreshToken, forKey: "ga.google.refresh")
                UserDefaults.standard.set(first.email, forKey: "ga.google.email")
            } else {
                UserDefaults.standard.removeObject(forKey: "ga.google.accounts")
                UserDefaults.standard.removeObject(forKey: "ga.google.refresh")
                UserDefaults.standard.removeObject(forKey: "ga.google.email")
            }
        }
    }

    private var storedSelectedIds: [String] {
        get { UserDefaults.standard.stringArray(forKey: "ga.google.selectedCalendars") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "ga.google.selectedCalendars") }
    }

    private var storedWriteCalendarId: String? {
        get { UserDefaults.standard.string(forKey: "ga.google.writeCalendar") }
        set { UserDefaults.standard.set(newValue, forKey: "ga.google.writeCalendar") }
    }

    private var didChooseCalendars: Bool {
        get { UserDefaults.standard.bool(forKey: "ga.google.calendarsChosen") }
        set { UserDefaults.standard.set(newValue, forKey: "ga.google.calendarsChosen") }
    }

    func restore() {
        accounts = storedAccounts
        email = Self.combinedEmail(accounts)
        selectedCalendarIds = Set(storedSelectedIds)
        writeCalendarId = storedWriteCalendarId
    }

    func connect(api: APIClient, presenter: ASWebAuthenticationPresentationContextProviding, adding: Bool = false) async {
        isConnecting = true
        lastError = nil
        defer { isConnecting = false }
        do {
            let redirect = "\(api.baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/api/google-calendar/callback"
            let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let authURL = try await api.startGoogleCalendar(redirectURI: redirect, state: state)
            guard let url = URL(string: authURL) else { throw APIClientError.invalidURL }
            let callback = try await webAuth(
                url: Self.accountPickerURL(url),
                presenter: presenter,
                ephemeral: adding || !accounts.isEmpty
            )
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let err = items.first(where: { $0.name == "error_description" || $0.name == "error" })?.value {
                throw APIClientError.badStatus(400, err)
            }
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                throw APIClientError.badStatus(400, "Google did not return an authorization code.")
            }
            let tokens = try await api.exchangeGoogleCalendar(code: code, redirectURI: redirect)
            upsertAccount(GoogleCalendarAccount(
                id: Self.accountId(email: tokens.email),
                refreshToken: tokens.refreshToken,
                email: tokens.email
            ))
            await refresh(api: api)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func disconnect(api: APIClient) async {
        for account in accounts {
            try? await api.revokeGoogleCalendar(refreshToken: account.refreshToken)
        }
        clearAll()
    }

    func disconnectAccount(_ id: String, api: APIClient) async {
        guard let account = accounts.first(where: { $0.id == id }) else { return }
        try? await api.revokeGoogleCalendar(refreshToken: account.refreshToken)
        storedAccounts = accounts.filter { $0.id != id }
        calendars.removeAll { $0.accountId == id }
        events.removeAll { event in
            !calendars.contains { $0.id == event.calendarId }
        }
        if accounts.isEmpty {
            clearAll()
            return
        }
        applySelection(from: calendars)
        await refreshEvents(api: api)
    }

    func refresh(api: APIClient, days: Int = 14) async {
        await refreshCalendars(api: api)
        await refreshEvents(api: api, days: days)
    }

    func refreshCalendars(api: APIClient) async {
        guard !accounts.isEmpty else {
            calendars = []
            selectedCalendarIds = []
            writeCalendarId = nil
            needsCalendarReconnect = false
            return
        }
        var next: [GoogleCalendar] = []
        var missingScope = false
        var lastMessage: String?
        for account in accounts {
            do {
                let listed = try await api.listGoogleCalendars(refreshToken: account.refreshToken)
                next.append(contentsOf: listed.map { calendar in
                    var copy = calendar
                    copy.accountId = account.id
                    copy.accountEmail = account.email
                    return copy
                })
            } catch {
                let message = error.localizedDescription
                if isMissingCalendarListScope(message) {
                    missingScope = true
                } else {
                    lastMessage = message
                }
            }
        }
        calendars = next
        needsCalendarReconnect = missingScope && next.isEmpty
        if let lastMessage { lastError = lastMessage }
        applySelection(from: next)
    }

    func refreshEvents(api: APIClient, days: Int = 14) async {
        guard !accounts.isEmpty else {
            events = []
            return
        }
        isLoadingEvents = true
        defer { isLoadingEvents = false }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
        let timeMin = ISO8601DateFormatter().string(from: start)
        let timeMax = ISO8601DateFormatter().string(from: end)
        var merged: [CalendarEvent] = []
        for account in accounts {
            let ids = calendars
                .filter { $0.accountId == account.id && selectedCalendarIds.contains($0.id) }
                .map(\.id)
            guard !ids.isEmpty else { continue }
            do {
                let listed = try await api.listCalendarEvents(
                    refreshToken: account.refreshToken,
                    timeMin: timeMin,
                    timeMax: timeMax,
                    calendarIds: ids
                )
                merged.append(contentsOf: listed.map { event in
                    var copy = event
                    copy.id = "\(account.id)|\(event.calendarId ?? "")|\(event.id)"
                    return copy
                })
            } catch {
                lastError = error.localizedDescription
            }
        }
        var seen = Set<String>()
        events = merged.filter { event in
            let key = "\(event.calendarId ?? "")|\(event.start)|\(event.summary)"
            return seen.insert(key).inserted
        }.sorted { $0.start < $1.start }
    }

    func toggleCalendar(_ id: String, api: APIClient) async {
        if selectedCalendarIds.contains(id) {
            selectedCalendarIds.remove(id)
        } else {
            selectedCalendarIds.insert(id)
        }
        didChooseCalendars = true
        storedSelectedIds = Array(selectedCalendarIds)
        await refreshEvents(api: api)
    }

    func setWriteCalendar(_ id: String, api: APIClient) async {
        guard calendars.contains(where: { $0.id == id && $0.canWrite }) else { return }
        writeCalendarId = id
        storedWriteCalendarId = id
        didChooseCalendars = true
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
        guard let token = token(for: writeCalendar) else {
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
            timeZone: timeZone,
            calendarId: writeCalendar?.id
        )
        let syncedId = event.calendarId ?? writeCalendar?.id
        if let syncedId, selectedCalendarIds.contains(syncedId) {
            var copy = event
            copy.id = "\(writeCalendar?.accountId ?? "")|\(syncedId)|\(event.id)"
            events.insert(copy, at: 0)
            events.sort { $0.start < $1.start }
        }
    }

    func calendars(for accountId: String) -> [GoogleCalendar] {
        calendars.filter { $0.accountId == accountId }
    }

    private func upsertAccount(_ account: GoogleCalendarAccount) {
        var next = accounts
        if let index = next.firstIndex(where: { $0.id == account.id || emailsMatch($0.email, account.email) }) {
            next[index] = account
        } else {
            next.append(account)
        }
        storedAccounts = next
    }

    private func token(for calendar: GoogleCalendar?) -> String? {
        if let accountId = calendar?.accountId,
           let token = accounts.first(where: { $0.id == accountId })?.refreshToken {
            return token
        }
        return accounts.first?.refreshToken
    }

    private func clearAll() {
        storedAccounts = []
        storedSelectedIds = []
        storedWriteCalendarId = nil
        didChooseCalendars = false
        email = nil
        events = []
        calendars = []
        selectedCalendarIds = []
        writeCalendarId = nil
        needsCalendarReconnect = false
        lastError = nil
    }

    private func applySelection(from calendars: [GoogleCalendar]) {
        let validStored = storedSelectedIds.filter { id in calendars.contains { $0.id == id } }
        if didChooseCalendars {
            selectedCalendarIds = Set(validStored)
        } else if validStored.isEmpty {
            selectedCalendarIds = Set(calendars.map(\.id))
            didChooseCalendars = true
        } else {
            selectedCalendarIds = Set(validStored)
            didChooseCalendars = true
        }
        storedSelectedIds = Array(selectedCalendarIds)

        if let storedWrite = storedWriteCalendarId,
           calendars.contains(where: { $0.id == storedWrite && $0.canWrite }) {
            writeCalendarId = storedWrite
        } else {
            writeCalendarId = selectedCalendars.first(where: \.canWrite)?.id
                ?? calendars.first(where: { $0.isPrimary && $0.canWrite })?.id
                ?? calendars.first(where: \.canWrite)?.id
            storedWriteCalendarId = writeCalendarId
        }
    }

    private func emailsMatch(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        return a.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            == b.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func isMissingCalendarListScope(_ message: String) -> Bool {
        let value = message.lowercased()
        return value.contains("insufficient")
            || value.contains("insufficientpermissions")
            || value.contains("calendarlist")
            || value.contains("choose which calendars")
            || value.contains("reconnect") && value.contains("calendar")
    }

    private static func accountId(email: String?) -> String {
        let trimmed = email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return trimmed.isEmpty ? UUID().uuidString : trimmed
    }

    private static func combinedEmail(_ accounts: [GoogleCalendarAccount]) -> String? {
        let labels = accounts.map(\.displayEmail)
        return labels.isEmpty ? nil : labels.joined(separator: " · ")
    }

    private static func accountPickerURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "prompt" }
        items.append(URLQueryItem(name: "prompt", value: "select_account consent"))
        components.queryItems = items
        return components.url ?? url
    }

    private var authSession: ASWebAuthenticationSession?

    private func webAuth(
        url: URL,
        presenter: ASWebAuthenticationPresentationContextProviding,
        ephemeral: Bool
    ) async throws -> URL {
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
            session.prefersEphemeralWebBrowserSession = ephemeral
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
