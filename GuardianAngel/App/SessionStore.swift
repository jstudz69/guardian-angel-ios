import Foundation

@MainActor
@Observable
final class SessionStore {
    var isSignedIn = false
    var displayName = "Guardian"
    var email = ""

    func signIn(email: String, name: String?) {
        self.email = email
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            displayName = name
        } else {
            displayName = email.split(separator: "@").first.map(String.init) ?? "Guardian"
        }
        isSignedIn = true
    }

    func signOut() {
        isSignedIn = false
        displayName = "Guardian"
        email = ""
    }
}
