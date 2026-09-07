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
                    VStack(spacing: 6) {
                        Circle()
                            .fill(on ? Theme.lime : Theme.fill)
                            .frame(width: 5, height: 5)
                        Text(item.compactLabel)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(on ? Theme.lime : Theme.faint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.compactLabel)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.bottom, 10)
        .background(Theme.bg)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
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
                Text(String(session.displayName.prefix(1)).uppercased())
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .frame(width: 30, height: 30)
                    .background(Theme.fill)
                    .overlay {
                        if selection == .profile {
                            Rectangle().stroke(Theme.lime, lineWidth: 1)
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
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1)
        }
    }
}

struct NightHeader: View {
    var tab: AppTab
    var status: String?
    var onOpenProfile: (() -> Void)?

    @Environment(SessionStore.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(tab.eyebrow)
                .font(TypeScale.kicker)
                .tracking(1.3)
                .textCase(.uppercase)
                .foregroundStyle(Theme.faint)
                .lineLimit(1)

            Spacer(minLength: 8)

            if let status {
                Text(status)
                    .font(TypeScale.kicker)
                    .tracking(1.1)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.lime)
            }

            if tab != .profile, let onOpenProfile {
                Button(action: onOpenProfile) {
                    Text(String(session.displayName.prefix(1)).uppercased())
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .frame(width: 30, height: 30)
                        .background(Theme.fill)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Profile")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, sizeClass == .compact ? 8 : 18)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
        }
    }
}
