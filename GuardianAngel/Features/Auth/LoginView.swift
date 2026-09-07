import SwiftUI
import UIKit

struct LoginView: View {
    @Environment(SessionStore.self) private var session
    @State private var mode: Mode = .signIn
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?

    private enum Mode {
        case signIn, signUp
    }

    private var canSignIn: Bool {
        email.contains("@") && password.count >= 6
    }

    private var canSignUp: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && canSignIn
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Guardian Angel")
                        .font(TypeScale.kicker)
                        .tracking(1.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.lime)
                    Text(mode == .signIn ? "Sign in" : "Create account")
                        .font(TypeScale.title)
                        .foregroundStyle(Theme.text)
                    Text("Same account as the web app. Supabase auth wires in next.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                }

                HStack(spacing: 16) {
                    modeButton("Sign in", .signIn)
                    modeButton("Sign up", .signUp)
                }

                VStack(spacing: 12) {
                    if mode == .signUp {
                        field("Name", text: $name, contentType: .name)
                    }
                    field("Email", text: $email, contentType: .emailAddress, keyboard: .emailAddress)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .padding(14)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                        .tint(Theme.lime)
                }

                if let error {
                    Text(error)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.coral)
                }

                Button(action: submit) {
                    Text(mode == .signIn ? "Continue" : "Create account")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.lime)
                        .foregroundStyle(Theme.bg)
                }
                .buttonStyle(.plain)
                .disabled(mode == .signIn ? !canSignIn : !canSignUp)
                .opacity((mode == .signIn ? canSignIn : canSignUp) ? 1 : 0.4)

                #if DEBUG
                Button("Continue without account (debug)") {
                    session.signIn(email: "dev@local", name: "Dev")
                }
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.faint)
                #endif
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
            Text(title)
                .font(TypeScale.kicker)
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(mode == value ? Theme.lime : Theme.faint)
        }
        .buttonStyle(.plain)
    }

    private func field(
        _ title: String,
        text: Binding<String>,
        contentType: UITextContentType,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        TextField(title, text: text)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress ? .never : .words)
            .padding(14)
            .background(Theme.fill)
            .foregroundStyle(Theme.text)
            .tint(Theme.lime)
    }

    private func submit() {
        error = nil
        guard canSignIn else {
            error = "Enter a valid email and a password of at least 6 characters."
            return
        }
        session.signIn(email: email, name: mode == .signUp ? name : nil)
    }
}

#Preview {
    LoginView()
        .environment(SessionStore())
}
