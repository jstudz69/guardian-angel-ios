import AuthenticationServices
import Foundation
import Supabase
import UIKit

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
        APIClient(
            accessToken: { [weak self] in self?.accessToken },
            refreshAccessToken: { [weak self] in
                await self?.refreshSession()
            }
        )
    }

    private var authListener: Task<Void, Never>?

    init() {
        if let config = Self.cachedConfig(), let url = URL(string: config.url), !config.anonKey.isEmpty {
            let supabase = Self.makeClient(url: url, anonKey: config.anonKey)
            client = supabase
            isConfigured = true
            if let session = supabase.auth.currentSession, !session.isExpired {
                apply(session: session)
            }
            listenForAuthChanges()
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
            listenForAuthChanges()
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

    func refreshSession() async {
        guard let client else { return }
        do {
            let session = try await client.auth.session
            apply(session: session)
        } catch {
            if isSignedIn {
                lastError = error.localizedDescription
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

    func signInWithGoogle() async throws {
        guard let client else { throw APIClientError.notConfigured }
        do {
            let session = try await client.auth.signInWithOAuth(
                provider: .google,
                redirectTo: Self.oauthRedirectURL
            )
            apply(session: session)
            await loadProfile()
        } catch {
            if Self.isUserCancel(error) { return }
            throw error
        }
    }

    func signInWithApple() async throws {
        guard let client else { throw APIClientError.notConfigured }
        do {
            let credential = try await AppleSignInController().start()
            guard let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
                throw APIClientError.badStatus(401, "Apple did not return an identity token.")
            }
            let session = try await client.auth.signInWithIdToken(
                credentials: .init(provider: .apple, idToken: token)
            )
            apply(session: session)
            if let fullName = Self.displayName(from: credential.fullName) {
                displayName = fullName
                _ = try? await client.auth.update(user: UserAttributes(data: [
                    "name": .string(fullName),
                    "full_name": .string(fullName),
                ]))
                try? await upsertProfile(name: fullName)
            } else {
                await loadProfile()
            }
        } catch {
            if Self.isUserCancel(error) { return }
            throw error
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

    private static let oauthRedirectURL = URL(string: "guardianangel://auth/callback")!

    private static func makeClient(url: URL, anonKey: String) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: url,
            supabaseKey: anonKey,
            options: SupabaseClientOptions(auth: .init(
                redirectToURL: oauthRedirectURL,
                emitLocalSessionAsInitialSession: true
            ))
        )
    }

    private func listenForAuthChanges() {
        guard let client, authListener == nil else { return }
        authListener = Task { [weak self] in
            for await (_, session) in client.auth.authStateChanges {
                guard let session else { continue }
                await self?.apply(session: session)
            }
        }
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
        } else if case .string(let name)? = meta["full_name"], !name.isEmpty {
            displayName = name
        } else {
            displayName = email.split(separator: "@").first.map(String.init) ?? "Guardian"
        }
        isSignedIn = true
    }

    private static func displayName(from components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let formatted = PersonNameComponentsFormatter().string(from: components)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }

    private static func isUserCancel(_ error: Error) -> Bool {
        if let auth = error as? ASAuthorizationError, auth.code == .canceled { return true }
        let ns = error as NSError
        return ns.domain == ASWebAuthenticationSessionErrorDomain
            && ns.code == ASWebAuthenticationSessionError.canceledLogin.rawValue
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

private final class AppleSignInController: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    private var retain: AppleSignInController?

    func start() async throws -> ASAuthorizationAppleIDCredential {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            retain = self
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.email, .fullName]
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        defer { retain = nil }
        if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
            continuation?.resume(returning: credential)
        } else {
            continuation?.resume(throwing: APIClientError.badStatus(401, "Apple did not return an identity token."))
        }
        continuation = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        defer { retain = nil }
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
