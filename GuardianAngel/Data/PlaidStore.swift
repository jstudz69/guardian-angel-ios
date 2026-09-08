import Foundation
import AuthenticationServices
import Supabase

struct PlaidHostedLink: Decodable {
    var linkToken: String
    var hostedLinkUrl: String?
}

struct PlaidLinkSession: Decodable {
    var publicToken: String?
    var status: String?
}

struct PlaidExchange: Decodable {
    var accessToken: String
    var itemId: String
}

struct PlaidAccount: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var officialName: String?
    var type: String
    var subtype: String?
    var mask: String?
    var available: Double?
    var current: Double?
    var limit: Double?
    var isoCurrencyCode: String?

    var title: String {
        let base = officialName ?? name
        return mask.map { "\(base) ···\($0)" } ?? base
    }

    var isLiability: Bool {
        let kind = type.lowercased()
        return kind == "credit" || kind == "loan"
    }

    var displayBalance: Double? {
        isLiability ? (current ?? available) : (available ?? current)
    }
}

struct PlaidAccountsResponse: Decodable {
    var accounts: [PlaidAccount]
    var institutionName: String?
}

struct PlaidBankTransaction: Decodable, Identifiable, Equatable {
    var id: String
    var date: String
    var name: String
    var merchantName: String?
    var amount: Double
    var category: String
    var pending: Bool

    var isIncome: Bool { amount < 0 }
    var dollars: Double { abs(amount) }
    var displayName: String { merchantName ?? name }
}

struct PlaidTransactionsResponse: Decodable {
    var transactions: [PlaidBankTransaction]
    var total: Int?
    var startDate: String?
    var endDate: String?
}

func mapPlaidCategory(_ raw: String) -> String {
    let value = raw.uppercased()
    if value.contains("INCOME") || value.contains("TRANSFER_IN") { return SpendCategory.income.rawValue }
    if value.contains("FOOD") || value.contains("GROCER") || value.contains("RESTAURANT") { return SpendCategory.food.rawValue }
    if value.contains("TRANSPORT") || value.contains("GAS") || value.contains("TRAVEL") { return SpendCategory.transport.rawValue }
    if value.contains("RENT") || value.contains("MORTGAGE") || value.contains("HOUSING") { return SpendCategory.housing.rawValue }
    if value.contains("UTIL") { return SpendCategory.utilities.rawValue }
    if value.contains("ENTERTAIN") || value.contains("RECREATION") { return SpendCategory.entertainment.rawValue }
    if value.contains("SHOP") || value.contains("MERCHANDISE") || value.contains("GENERAL") { return SpendCategory.shopping.rawValue }
    if value.contains("MEDICAL") || value.contains("HEALTH") { return SpendCategory.health.rawValue }
    if value.contains("LOAN") || value.contains("BANK") || value.contains("FEE") || value.contains("TRANSFER") { return SpendCategory.financial.rawValue }
    return SpendCategory.other.rawValue
}

@MainActor
@Observable
final class PlaidStore {
    var accessToken: String?
    var itemId: String?
    var institutionName: String?
    var accounts: [PlaidAccount] = []
    var transactions: [PlaidBankTransaction] = []
    var isConnecting = false
    var isLoading = false
    var lastError: String?

    var isConnected: Bool { accessToken != nil }

    private var userId: String?
    private var client: SupabaseClient?
    private var authSession: ASWebAuthenticationSession?
    private var pollTask: Task<String?, Never>?

    var statusLabel: String {
        if isConnecting { return "Opening Plaid…" }
        if isConnected {
            return "● \(institutionName?.lowercased() ?? "bank") connected"
        }
        return "● not connected"
    }

    func attach(client: SupabaseClient?, userId: String?) async {
        self.client = client
        self.userId = userId
        accessToken = nil
        itemId = nil
        institutionName = nil
        accounts = []
        transactions = []
        lastError = nil
        guard let userId else { return }
        switch await loadRemote(userId: userId) {
        case .linked(let access, let item):
            accessToken = access
            itemId = item
            persistLocal(userId: userId, access: access, item: item)
        case .disconnected:
            clearLocal(userId: userId)
        case .absent:
            if let local = loadLocal(userId: userId) {
                accessToken = local.access
                itemId = local.item
                await saveRemote(access: local.access, item: local.item)
            }
        case .unavailable:
            if let local = loadLocal(userId: userId) {
                accessToken = local.access
                itemId = local.item
            }
        }
    }

    func refresh(api: APIClient) async {
        guard let token = accessToken else { return }
        isLoading = true
        lastError = nil
        defer { isLoading = false }
        do {
            async let accountsResult = api.plaidAccounts(accessToken: token)
            async let txResult = api.plaidTransactions(accessToken: token)
            let accountsResponse = try await accountsResult
            let txResponse = try await txResult
            accounts = accountsResponse.accounts
            institutionName = accountsResponse.institutionName
            transactions = txResponse.transactions
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connect(api: APIClient, presenter: ASWebAuthenticationPresentationContextProviding) async {
        guard let userId else {
            lastError = "Sign in to connect a bank."
            return
        }
        isConnecting = true
        lastError = nil
        defer {
            isConnecting = false
            pollTask?.cancel()
            pollTask = nil
        }
        do {
            let hosted = try await api.createPlaidHostedLink(clientUserId: userId)
            guard let urlString = hosted.hostedLinkUrl, let url = URL(string: urlString) else {
                throw APIClientError.badStatus(500, "Plaid did not return a Hosted Link URL.")
            }
            pollTask = Task { await pollPublicToken(api: api, linkToken: hosted.linkToken) }
            var cancelled = false
            do {
                _ = try await webAuth(url: url, presenter: presenter)
            } catch {
                if (error as NSError).code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                    cancelled = true
                } else {
                    throw error
                }
            }
            var publicToken = await pollTask?.value
            if publicToken == nil {
                let session = try await api.plaidLinkSession(linkToken: hosted.linkToken)
                if session.status == "exited", session.publicToken == nil {
                    return
                }
                publicToken = session.publicToken
            }
            guard let publicToken else {
                if cancelled { return }
                lastError = "Bank connection was not completed."
                return
            }
            let exchanged = try await api.exchangePlaidPublicToken(publicToken)
            accessToken = exchanged.accessToken
            itemId = exchanged.itemId
            persistLocal(userId: userId, access: exchanged.accessToken, item: exchanged.itemId)
            await saveRemote(access: exchanged.accessToken, item: exchanged.itemId)
            await refresh(api: api)
        } catch {
            if (error as NSError).code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                return
            }
            lastError = error.localizedDescription
        }
    }

    func disconnect() async {
        if let userId {
            clearLocal(userId: userId)
            await saveRemoteDisconnected()
        }
        accessToken = nil
        itemId = nil
        institutionName = nil
        accounts = []
        transactions = []
        lastError = nil
    }

    func spend(in range: (start: String, end: String)) -> Double {
        posted(in: range).filter { !$0.isIncome }.reduce(0) { $0 + $1.dollars }
    }

    func income(in range: (start: String, end: String)) -> Double {
        posted(in: range).filter(\.isIncome).reduce(0) { $0 + $1.dollars }
    }

    func posted(in range: (start: String, end: String)) -> [PlaidBankTransaction] {
        transactions.filter { !$0.pending && inRange($0.date, start: range.start, end: range.end) }
    }

    private func pollPublicToken(api: APIClient, linkToken: String) async -> String? {
        for _ in 0 ..< 150 {
            if Task.isCancelled { return nil }
            if let session = try? await api.plaidLinkSession(linkToken: linkToken) {
                if let token = session.publicToken {
                    await MainActor.run { self.authSession?.cancel() }
                    return token
                }
                if session.status == "exited" { return nil }
            }
            try? await Task.sleep(for: .milliseconds(800))
        }
        return nil
    }

    private func webAuth(url: URL, presenter: ASWebAuthenticationPresentationContextProviding) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "guardianangel") { callback, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: APIClientError.badStatus(400, "Bank sign-in was cancelled."))
                }
            }
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }
    }

    private static func accessKey(_ userId: String) -> String { "ga.plaid.access.\(userId)" }
    private static func itemKey(_ userId: String) -> String { "ga.plaid.item.\(userId)" }

    private func loadLocal(userId: String) -> (access: String, item: String)? {
        guard let access = UserDefaults.standard.string(forKey: Self.accessKey(userId)), !access.isEmpty else { return nil }
        return (access, UserDefaults.standard.string(forKey: Self.itemKey(userId)) ?? "")
    }

    private func persistLocal(userId: String, access: String, item: String) {
        UserDefaults.standard.set(access, forKey: Self.accessKey(userId))
        UserDefaults.standard.set(item, forKey: Self.itemKey(userId))
    }

    private func clearLocal(userId: String) {
        UserDefaults.standard.removeObject(forKey: Self.accessKey(userId))
        UserDefaults.standard.removeObject(forKey: Self.itemKey(userId))
    }

    private enum RemotePlaid {
        case unavailable
        case absent
        case disconnected
        case linked(access: String, item: String)
    }

    private func loadRemote(userId: String) async -> RemotePlaid {
        guard let client else { return .unavailable }
        struct Row: Decodable {
            var plaid: FlexPlaid?
        }
        do {
            let row: Row? = try await client.from("user_connections")
                .select("plaid")
                .eq("user_id", value: userId)
                .maybeSingle()
                .execute()
                .value
            guard let row else { return .absent }
            guard let plaid = row.plaid else { return .absent }
            if plaid.disconnected { return .disconnected }
            guard let access = plaid.accessToken, !access.isEmpty else { return .absent }
            return .linked(access: access, item: plaid.itemId ?? "")
        } catch {
            return .unavailable
        }
    }

    private func saveRemote(access: String, item: String) async {
        guard let client, let userId else { return }
        struct Write: Encodable {
            var user_id: String
            var plaid: Payload
            var updated_at: String
            struct Payload: Encodable {
                var accessToken: String
                var itemId: String
            }
        }
        try? await client.from("user_connections").upsert(
            Write(user_id: userId, plaid: .init(accessToken: access, itemId: item), updated_at: ISO8601DateFormatter().string(from: Date())),
            onConflict: "user_id"
        ).execute()
    }

    private func saveRemoteDisconnected() async {
        guard let client, let userId else { return }
        struct Write: Encodable {
            var user_id: String
            var plaid: Payload
            var updated_at: String
            struct Payload: Encodable { var disconnected: Bool }
        }
        try? await client.from("user_connections").upsert(
            Write(user_id: userId, plaid: .init(disconnected: true), updated_at: ISO8601DateFormatter().string(from: Date())),
            onConflict: "user_id"
        ).execute()
    }
}

private struct FlexPlaid: Decodable {
    var accessToken: String?
    var itemId: String?
    var disconnected: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
            ?? c.decodeIfPresent(String.self, forKey: .access_token)
        itemId = try c.decodeIfPresent(String.self, forKey: .itemId)
            ?? c.decodeIfPresent(String.self, forKey: .item_id)
        disconnected = try c.decodeIfPresent(Bool.self, forKey: .disconnected) ?? false
    }

    enum CodingKeys: String, CodingKey {
        case accessToken, itemId, disconnected
        case access_token
        case item_id
    }
}
