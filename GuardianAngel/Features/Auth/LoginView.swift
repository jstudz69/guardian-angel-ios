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
    private var oauthReady: Bool { session.isConfigured && !loading }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    NightKicker(text: "Trellis", color: Theme.lime)
                    Text(mode == .signIn ? "Welcome back" : "Create your board")
                        .font(.system(size: 34, weight: .medium))
                        .tracking(-0.6)
                        .foregroundStyle(Theme.text)
                    Text(session.isConfigured
                         ? "Habits, money, and health on one board."
                         : "Connecting to Trellis…")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.muted)
                }

                VStack(spacing: 12) {
                    BrandSignInButton(kind: .apple, enabled: oauthReady) {
                        run { try await session.signInWithApple() }
                    }
                    BrandSignInButton(kind: .google, enabled: oauthReady) {
                        run { try await session.signInWithGoogle() }
                    }
                }

                HStack(spacing: 12) {
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Text("or email")
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.dim)
                    Rectangle().fill(Theme.hairline).frame(height: 1)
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
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 48)
        }
        .scrollIndicators(.hidden)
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

private struct BrandSignInButton: View {
    enum Kind { case apple, google }

    var kind: Kind
    var enabled: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                mark
                Text(kind == .apple ? "Sign in with Apple" : "Sign in with Google")
                    .font(.system(size: 17, weight: .medium))
            }
            .foregroundStyle(kind == .apple ? Color.black : Color(red: 31 / 255, green: 31 / 255, blue: 31 / 255))
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if kind == .google {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color(red: 116 / 255, green: 119 / 255, blue: 117 / 255).opacity(0.45), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(kind == .apple ? "Sign in with Apple" : "Sign in with Google")
    }

    @ViewBuilder
    private var mark: some View {
        switch kind {
        case .apple:
            Image(systemName: "apple.logo")
                .font(.system(size: 18, weight: .medium))
        case .google:
            GoogleGMark()
                .frame(width: 18, height: 18)
        }
    }
}

private struct GoogleGMark: View {
    var body: some View {
        Canvas { context, size in
            let line = min(size.width, size.height) * 0.18
            let inset = line / 2 + 0.4
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            var ring = Path()
            ring.addArc(
                center: CGPoint(x: rect.midX, y: rect.midY),
                radius: rect.width / 2,
                startAngle: .degrees(38),
                endAngle: .degrees(322),
                clockwise: false
            )
            context.stroke(
                ring,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(red: 66 / 255, green: 133 / 255, blue: 244 / 255), location: 0),
                        .init(color: Color(red: 52 / 255, green: 168 / 255, blue: 83 / 255), location: 0.32),
                        .init(color: Color(red: 251 / 255, green: 188 / 255, blue: 5 / 255), location: 0.55),
                        .init(color: Color(red: 234 / 255, green: 67 / 255, blue: 53 / 255), location: 0.78),
                        .init(color: Color(red: 66 / 255, green: 133 / 255, blue: 244 / 255), location: 1),
                    ]),
                    startPoint: CGPoint(x: size.width, y: size.height * 0.35),
                    endPoint: CGPoint(x: 0, y: size.height)
                ),
                style: StrokeStyle(lineWidth: line, lineCap: .butt)
            )
            var bar = Path()
            let y = rect.midY
            bar.move(to: CGPoint(x: rect.midX - line * 0.1, y: y))
            bar.addLine(to: CGPoint(x: rect.maxX + inset * 0.15, y: y))
            context.stroke(
                bar,
                with: .color(Color(red: 66 / 255, green: 133 / 255, blue: 244 / 255)),
                style: StrokeStyle(lineWidth: line, lineCap: .butt)
            )
        }
    }
}
