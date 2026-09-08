import Foundation
import Supabase

@MainActor
@Observable
final class SessionStore {
    var isBootstrapping = true
    var isConfigured = false
    var isSignedIn = false
    var userId: String?
    var displayName = "Guardian"
    var email = ""
    var createdAt = ""
    var accessToken: String?
    var lastError: String?

    private(set) var client: SupabaseClient?

    var api: APIClient {
        APIClient(accessToken: { [weak self] in self?.accessToken })
    }

    init() {
        if let config = Self.cachedConfig(), let url = URL(string: config.url), !config.anonKey.isEmpty {
            let supabase = Self.makeClient(url: url, anonKey: config.anonKey)
            client = supabase
            isConfigured = true
            if let session = supabase.auth.currentSession, !session.isExpired {
                apply(session: session)
            }
            isBootstrapping = false
        }
    }

    func bootstrap() async {
        lastError = nil
        if client == nil {
            isBootstrapping = true
        }
        defer { isBootstrapping = false }
        do {
            let config = try await Task.detached { try await APIClient().authConfig() }.value
            guard let url = URL(string: config.url), !config.anonKey.isEmpty else {
                throw APIClientError.notConfigured
            }
            Self.cache(config)
            if client == nil {
                client = Self.makeClient(url: url, anonKey: config.anonKey)
            }
            isConfigured = true
            if let client {
                do {
                    let session = try await client.auth.session
                    apply(session: session)
                } catch {
                    if isSignedIn {
                        lastError = error.localizedDescription
                    }
                }
            }
            if isSignedIn {
                await loadProfile()
            }
        } catch {
            lastError = error.localizedDescription
            if client == nil {
                isConfigured = false
            }
        }
    }

    func signIn(email: String, password: String) async throws {
        guard let client else { throw APIClientError.notConfigured }
        let session = try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), password: password)
        apply(session: session)
        await loadProfile()
    }

    func signUp(name: String, email: String, password: String) async throws {
        guard let client else { throw APIClientError.notConfigured }
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let response = try await client.auth.signUp(
            email: trimmed,
            password: password,
            data: ["name": .string(name)]
        )
        if let session = response.session {
            apply(session: session)
            await loadProfile()
        } else {
            throw APIClientError.badStatus(401, "Check your email to confirm the account, then sign in.")
        }
    }

    func signOut() async {
        try? await client?.auth.signOut()
        isSignedIn = false
        userId = nil
        displayName = "Guardian"
        email = ""
        createdAt = ""
        accessToken = nil
    }

    func updateName(_ name: String) async throws {
        displayName = name
        try await upsertProfile(name: name)
    }

    private static func makeClient(url: URL, anonKey: String) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: url,
            supabaseKey: anonKey,
            options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
        )
    }

    private func apply(session: Session) {
        if session.isExpired { return }
        userId = session.user.id.uuidString.lowercased()
        email = session.user.email ?? ""
        createdAt = session.user.createdAt.ISO8601Format()
        accessToken = session.accessToken
        let meta = session.user.userMetadata
        if case .string(let name)? = meta["name"], !name.isEmpty {
            displayName = name
        } else {
            displayName = email.split(separator: "@").first.map(String.init) ?? "Guardian"
        }
        isSignedIn = true
    }

    private func loadProfile() async {
        guard let client, let userId else { return }
        struct ProfileRow: Decodable {
            var id: String
            var name: String?
            var email: String?
            var createdAt: String?
            enum CodingKeys: String, CodingKey {
                case id, name, email
                case createdAt = "created_at"
            }
        }
        do {
            let row: ProfileRow = try await client
                .from("profiles")
                .select()
                .eq("id", value: userId)
                .single()
                .execute()
                .value
            if let name = row.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                displayName = name
            }
            if let mail = row.email, !mail.isEmpty { email = mail }
        } catch {
            try? await upsertProfile(name: displayName)
        }
    }

    private func upsertProfile(name: String) async throws {
        guard let client, let userId else { return }
        struct ProfileWrite: Encodable {
            var id: String
            var name: String
            var email: String
            var updated_at: String
        }
        try await client.from("profiles").upsert(
            ProfileWrite(id: userId, name: name, email: email, updated_at: ISO8601DateFormatter().string(from: Date()))
        ).execute()
    }

    private static let cacheURLKey = "ga.auth.url"
    private static let cacheKeyKey = "ga.auth.anon"

    private static func cachedConfig() -> AuthConfig? {
        let url = UserDefaults.standard.string(forKey: cacheURLKey) ?? ""
        let key = UserDefaults.standard.string(forKey: cacheKeyKey) ?? ""
        guard !url.isEmpty, !key.isEmpty else { return nil }
        return AuthConfig(url: url, anonKey: key)
    }

    private static func cache(_ config: AuthConfig) {
        UserDefaults.standard.set(config.url, forKey: cacheURLKey)
        UserDefaults.standard.set(config.anonKey, forKey: cacheKeyKey)
    }
}
