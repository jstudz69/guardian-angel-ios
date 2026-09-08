import SwiftUI

struct NightTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.tabBar) { item in
                let on = item == selection
                Button {
                    selection = item
                } label: {
                    VStack(spacing: 7) {
                        Circle()
                            .stroke(on ? Theme.lime : Theme.faint, lineWidth: on ? 0 : 1)
                            .background(Circle().fill(on ? Theme.lime : Color.clear))
                            .frame(width: 8, height: 8)
                        Text(item.compactLabel)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .tracking(0.6)
                            .textCase(.uppercase)
                            .foregroundStyle(on ? Theme.lime : Theme.faint)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.compactLabel)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
        .padding(.horizontal, 4)
        .background(Theme.bg)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }
}

struct NightRail: View {
    @Environment(SessionStore.self) private var session
    @Binding var selection: AppTab

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 0)
                .stroke(Theme.lime, lineWidth: 2)
                .frame(width: 26, height: 26)
                .padding(.top, 22)

            VStack(spacing: 20) {
                ForEach(AppTab.rail) { item in
                    let on = item == selection
                    Button {
                        selection = item
                    } label: {
                        Text(item.railLabel)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .tracking(1.1)
                            .textCase(.uppercase)
                            .foregroundStyle(on ? Theme.lime : Theme.faint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 30)
            .frame(maxHeight: .infinity)

            Button {
                selection = .profile
            } label: {
                avatar
                    .overlay {
                        if selection == .profile {
                            Circle().stroke(Theme.lime, lineWidth: 1)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")
            .padding(.bottom, 18)
        }
        .frame(width: 84)
        .background(Theme.bg)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.hairline).frame(width: 1)
        }
    }

    private var avatar: some View {
        Text(String(session.displayName.prefix(1)).uppercased())
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.text.opacity(0.8))
            .frame(width: 24, height: 24)
            .background(Circle().fill(Theme.fill))
    }
}

struct NightHeader: View {
    var tab: AppTab
    var eyebrow: String?
    var status: String?
    var actionLabel: String?
    var onAction: (() -> Void)?
    var onOpenProfile: (() -> Void)?

    @Environment(SessionStore.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(eyebrow ?? tab.eyebrow)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(Theme.faint)
                .lineLimit(1)

            Spacer(minLength: 8)

            if let status {
                Text(status)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(1.1)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.lime)
            }

            if let actionLabel, let onAction {
                Button(action: onAction) {
                    Text(actionLabel)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(1.1)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.lime)
                }
                .buttonStyle(.plain)
            }

            if tab != .profile, let onOpenProfile {
                Button(action: onOpenProfile) {
                    Text(String(session.displayName.prefix(1)).uppercased())
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.fill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Profile")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, sizeClass == .compact ? 8 : 16)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }
}

struct AskGuardianButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("✦")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Theme.bg)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Theme.lime))
                .shadow(color: .black.opacity(0.5), radius: 13, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Guardian")
    }
}
