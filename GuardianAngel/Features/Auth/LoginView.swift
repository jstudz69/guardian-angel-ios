import SwiftUI
import UIKit

struct LoginView: View {
    @Environment(SessionStore.self) private var session
    @State private var mode: Mode = .signIn
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var loading = false

    private enum Mode { case signIn, signUp }

    private var canSignIn: Bool { email.contains("@") && password.count >= 6 }
    private var canSignUp: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && canSignIn }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    NightKicker(text: "Trellis", color: Theme.lime)
                    Text(mode == .signIn ? "Sign in" : "Create account")
                        .font(TypeScale.title)
                        .foregroundStyle(Theme.text)
                    Text(session.isConfigured ? "Same account as the live app." : "Connecting to Guardian…")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                }

                HStack(spacing: 16) {
                    modeButton("Sign in", .signIn)
                    modeButton("Sign up", .signUp)
                }

                VStack(spacing: 12) {
                    if mode == .signUp {
                        NightField(title: "Name", text: $name)
                    }
                    NightField(title: "Email", text: $email, keyboard: .emailAddress)
                    NightField(title: "Password", text: $password, secure: true)
                }

                if let error = error ?? session.lastError {
                    Text(error)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.coral)
                }

                NightButton(
                    label: loading ? "Working…" : (mode == .signIn ? "Continue" : "Create account"),
                    enabled: session.isConfigured && !loading && (mode == .signIn ? canSignIn : canSignUp),
                    action: submit
                )

                VStack(spacing: 10) {
                    NightButton(
                        label: "Continue with Google",
                        variant: .ghost,
                        enabled: session.isConfigured && !loading,
                        action: { run { try await session.signInWithGoogle() } }
                    )
                    NightButton(
                        label: "Continue with Apple",
                        variant: .ghost,
                        enabled: session.isConfigured && !loading,
                        action: { run { try await session.signInWithApple() } }
                    )
                }
            }
            .padding(24)
        }
        .background(Theme.bg.ignoresSafeArea())
    }

    private func modeButton(_ title: String, _ value: Mode) -> some View {
        Button {
            mode = value
            error = nil
        } label: {
            NightKicker(text: title, color: mode == value ? Theme.lime : Theme.faint)
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        run {
            if mode == .signIn {
                try await session.signIn(email: email, password: password)
            } else {
                try await session.signUp(name: name, email: email, password: password)
            }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        loading = true
        error = nil
        Task {
            do {
                try await work()
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}
