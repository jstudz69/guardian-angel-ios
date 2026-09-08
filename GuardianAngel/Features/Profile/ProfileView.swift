import SwiftUI

struct ProfileView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(HealthMetricsStore.self) private var health
    @Environment(PlaidStore.self) private var plaid
    @State private var presenter = AuthPresenter()
    @State private var healthSyncing = false
    @State private var editing = false
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            NightHeader(tab: .profile)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 14) {
                        Text(String(session.displayName.prefix(1)).uppercased())
                            .font(.system(size: 22, weight: .medium, design: .monospaced))
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(Theme.fill))
                            .foregroundStyle(Theme.text)
                        VStack(alignment: .leading, spacing: 4) {
                            if editing {
                                NightField(title: "Name", text: $name)
                            } else {
                                Text(session.displayName)
                                    .font(TypeScale.title)
                                    .foregroundStyle(Theme.text)
                            }
                            Text(session.email)
                                .font(TypeScale.body)
                                .foregroundStyle(Theme.muted)
                        }
                    }

                    HStack {
                        NightButton(label: editing ? "Save" : "Edit details", variant: editing ? .solid : .ghost) {
                            if editing {
                                let trimmed = name.trimmingCharacters(in: .whitespaces)
                                Task { try? await session.updateName(trimmed) }
                                editing = false
                            } else {
                                name = session.displayName
                                editing = true
                            }
                        }
                        NightButton(label: "Sign out", variant: .ghost) {
                            Task { await session.signOut() }
                        }
                    }

                    HStack {
                        stat("Entries", store.data.journalEntries.count)
                        stat("Habits", store.data.habits.count)
                        stat("Goals", store.data.goals.count)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        NightKicker(text: "Connections", color: Theme.lime)
                        connection(
                            title: "Google Calendar",
                            detail: calendar.isConnected
                                ? "\(calendar.email ?? "Connected") · \(calendar.events.count) upcoming"
                                : "Used to plan around meetings. Not a tab.",
                            actionLabel: calendar.isConnecting ? "Connecting…" : (calendar.isConnected ? "Disconnect" : "Connect")
                        ) {
                            Task {
                                if calendar.isConnected {
                                    await calendar.disconnect(api: session.api)
                                } else {
                                    await calendar.connect(api: session.api, presenter: presenter)
                                }
                            }
                        }
                        if calendar.isConnected {
                            ForEach(calendar.events.prefix(3)) { event in
                                HStack {
                                    Text(event.timeLabel.isEmpty ? String(event.start.prefix(10)) : event.timeLabel)
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.dim)
                                        .frame(width: 88, alignment: .leading)
                                    Text(event.summary)
                                        .font(.system(size: 14))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                }
                            }
                        }
                        connection(
                            title: "Apple Health",
                            detail: health.summary?.connected == true
                                ? "Live · last upload \(health.summary?.lastUploadedAt.map { String($0.prefix(10)) } ?? "now")"
                                : HealthKitSync.isAvailable()
                                    ? "Sleep and movement upload in the background after you allow Health."
                                    : "Apple Health is not available on this device.",
                            actionLabel: HealthKitSync.isAvailable()
                                ? (healthSyncing || health.isUploading ? "Uploading…" : "Sync now")
                                : nil
                        ) {
                            Task { await syncHealth() }
                        }
                        connection(
                            title: plaid.institutionName ?? "Bank",
                            detail: plaid.isConnected
                                ? (plaid.accounts.isEmpty
                                   ? "Linked · syncing accounts"
                                   : "\(plaid.accounts.count) account\(plaid.accounts.count == 1 ? "" : "s") · live balances")
                                : "Connect Chase or another bank for live balances.",
                            actionLabel: plaid.isConnecting
                                ? "Connecting…"
                                : (plaid.isConnected ? "Disconnect" : "Connect")
                        ) {
                            Task {
                                if plaid.isConnected {
                                    await plaid.disconnect()
                                } else {
                                    await plaid.connect(api: session.api, presenter: presenter)
                                }
                            }
                        }
                        if let error = calendar.lastError ?? health.lastError ?? plaid.lastError {
                            Text(error).font(.system(size: 13)).foregroundStyle(Theme.coral)
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 40)
            }
        }
        .background(Theme.bg)
        .onAppear { name = session.displayName }
    }

    private func syncHealth() async {
        guard HealthKitSync.isAvailable() else { return }
        healthSyncing = true
        await health.push(days: 7, force: true)
        healthSyncing = false
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.text)
            NightKicker(text: label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func connection(title: String, detail: String, actionLabel: String?, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(TypeScale.body).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if let actionLabel {
                Button(actionLabel, action: action)
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.lime)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}
