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
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 16, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Theme.lime : Theme.faint)
                        Text(item.compactLabel)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .tracking(0.6)
                            .textCase(.uppercase)
                            .foregroundStyle(on ? Theme.lime : Theme.faint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.compactLabel)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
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
            RoundedRectangle(cornerRadius: 2)
                .stroke(Theme.lime, lineWidth: 2)
                .frame(width: 26, height: 26)
                .padding(.top, 22)

            VStack(spacing: 18) {
                ForEach(AppTab.rail) { item in
                    let on = item == selection
                    Button {
                        selection = item
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 14, weight: on ? .semibold : .regular))
                            Text(item.railLabel)
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .tracking(0.8)
                                .textCase(.uppercase)
                        }
                        .foregroundStyle(on ? Theme.lime : Theme.faint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 28)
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
            .foregroundStyle(Theme.bg)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Theme.text))
    }
}

struct NightHeader: View {
    var tab: AppTab
    var eyebrow: String?
    var status: String?
    var actionLabel: String?
    var onAction: (() -> Void)?
    var onOpenProfile: (() -> Void)?
    var onBack: (() -> Void)?

    @Environment(SessionStore.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                }
                Circle()
                    .fill(Theme.lime)
                    .frame(width: 7, height: 7)
                    .shadow(color: Theme.lime.opacity(0.8), radius: 4)
                Text("Trellis // Guardian")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.lime)
                Text("v2.4")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    Circle()
                        .fill(pillColor)
                        .frame(width: 6, height: 6)
                    Text(pillText)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Theme.bgRaised)
                .clipShape(RoundedRectangle(cornerRadius: 4))

                if tab != .profile, sizeClass != .regular, let onOpenProfile {
                    Button(action: onOpenProfile) {
                        Image(systemName: "person.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.bg)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.text))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Profile")
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(tab.compactLabel)
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.3)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if let actionLabel, let onAction {
                    Button(action: onAction) {
                        Text(actionLabel == "Add" ? "+ Add" : actionLabel)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.lime)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, sizeClass == .compact ? 6 : 14)
        .padding(.bottom, 10)
        .background(Theme.bg.opacity(0.92))
    }

    private var pillText: String {
        let raw = (status ?? "synced").lowercased()
        if raw.contains("not connected") { return "LINK" }
        if raw.contains("opening") || raw.contains("load") { return "LOADING" }
        if raw.contains("read") { return "READING" }
        if raw.contains("upload") { return "UPLOAD" }
        if raw.contains("connected") { return "SYNCED" }
        if raw.contains("off") { return "OFF" }
        return "SYNCED"
    }

    private var pillColor: Color {
        switch pillText {
        case "OFF", "LOADING": Theme.amber
        case "LINK": Theme.ice
        default: Theme.lime
        }
    }
}

struct AskGuardianButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "shield.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("Ask Guardian")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .textCase(.uppercase)
            }
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.lime))
            .shadow(color: Theme.lime.opacity(0.28), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Guardian")
    }
}
