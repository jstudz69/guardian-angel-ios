import SwiftUI
import UIKit

struct ProfileView: View {
    var onBack: (() -> Void)? = nil

    @Environment(SessionStore.self) private var session
    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(HealthMetricsStore.self) private var health
    @Environment(PlaidStore.self) private var plaid
    @Environment(HabitNotificationStore.self) private var notifications
    @State private var presenter = AuthPresenter()
    @State private var healthSyncing = false
    @State private var editing = false
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            NightHeader(tab: .profile, onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        NightKicker(text: "System navigation")
                        Spacer()
                        HStack(spacing: 6) {
                            Circle().fill(Theme.lime).frame(width: 6, height: 6)
                            Text(session.isSignedIn ? "Signed in" : "Offline")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.lime)
                        }
                    }
                    .padding(.horizontal, 2)

                    HStack(spacing: 12) {
                        Text(String(session.displayName.prefix(1)).uppercased())
                            .font(.system(size: 20, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.bg)
                            .frame(width: 52, height: 52)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.lime))
                        VStack(alignment: .leading, spacing: 4) {
                            if editing {
                                NightField(title: "Name", text: $name)
                            } else {
                                Text(session.displayName)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                            }
                            Text(session.email)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                            StatusBadge(text: "Active pilot", color: Theme.lime)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .instrumentCard()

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
                    }

                    HStack {
                        stat("Entries", store.data.journalEntries.count)
                        stat("Habits", store.data.habits.count)
                        stat("Goals", store.data.goals.count)
                    }
                    .padding(12)
                    .instrumentCard()

                    VStack(alignment: .leading, spacing: 12) {
                        NightKicker(text: "External telemetry feeds", color: Theme.lime)
                        connection(
                            title: "Google Calendar",
                            detail: calendar.isConnected
                                ? "\(calendar.email ?? "Connected") · \(calendar.selectedCalendars.count) synced\(calendar.writeCalendar.map { " · writes to \($0.summary)" } ?? "")"
                                : "Used to plan around meetings. Not a tab.",
                            actionLabel: calendar.isConnecting
                                ? "Connecting…"
                                : calendar.isConnected
                                    ? (calendar.accounts.count > 1 ? "Disconnect all" : "Disconnect")
                                    : "Connect"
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
                            Button {
                                Task { await calendar.connect(api: session.api, presenter: presenter, adding: true) }
                            } label: {
                                Text(calendar.isConnecting ? "Adding Google account…" : "Add Google account")
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.lime)
                            }
                            Text("Sign in with another Gmail or work account to sync those calendars too.")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                            if calendar.needsCalendarReconnect {
                                Text("Disconnect and connect again to choose which Google calendars to use.")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.amber)
                            }
                            if !calendar.calendars.isEmpty || !calendar.accounts.isEmpty {
                                NightKicker(text: "Calendars")
                                    .padding(.top, 4)
                                Text("Sync pulls events into Habits. Write is where Guardian creates events.")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.muted)
                                ForEach(calendar.accounts) { account in
                                    HStack {
                                        NightKicker(text: account.displayEmail, color: Theme.ice)
                                        Spacer()
                                        if calendar.accounts.count > 1 {
                                            Button("Remove") {
                                                Task { await calendar.disconnectAccount(account.id, api: session.api) }
                                            }
                                            .font(TypeScale.kicker)
                                            .foregroundStyle(Theme.muted)
                                        }
                                    }
                                    .padding(.top, 8)
                                    ForEach(calendar.calendars(for: account.id), id: \.rowId) { item in
                                        calendarRow(item)
                                    }
                                }
                            }
                            ForEach(calendar.events.prefix(3)) { event in
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(Color(hex: event.backgroundColor) ?? Theme.ice)
                                        .frame(width: 7, height: 7)
                                    Text(event.timeLabel.isEmpty ? String(event.start.prefix(10)) : event.timeLabel)
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.dim)
                                        .frame(width: 88, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.summary)
                                            .font(.system(size: 14))
                                            .foregroundStyle(Theme.text)
                                            .lineLimit(1)
                                        if let name = event.calendarName, !name.isEmpty {
                                            Text(name)
                                                .font(TypeScale.kicker)
                                                .foregroundStyle(Theme.quiet)
                                        }
                                    }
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
                        connection(
                            title: "Habit reminders",
                            detail: reminderDetail,
                            actionLabel: reminderAction
                        ) {
                            Task { await toggleReminders() }
                        }
                        if let error = calendar.lastError ?? health.lastError ?? plaid.lastError {
                            Text(error).font(.system(size: 13)).foregroundStyle(Theme.coral)
                        }
                    }
                    .padding(14)
                    .instrumentCard()

                    Button {
                        Task { await session.signOut() }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Sign out")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Ends the session on this device.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.coral.opacity(0.8))
                        }
                        .foregroundStyle(Theme.coral)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Theme.coral.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8).stroke(Theme.coral.opacity(0.45), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .padding(.bottom, 108)
            }
        }
        .background(Theme.bg)
        .onAppear { name = session.displayName }
        .task { await notifications.refreshAuthorization() }
    }

    private var reminderDetail: String {
        if notifications.authorization == .denied {
            return "Notifications are off in iOS Settings."
        }
        if notifications.isAuthorized, notifications.isEnabled {
            return "On · timed routines, ToDos, and plan blocks."
        }
        if notifications.isAuthorized {
            return "Off. Timed Habits events stay quiet."
        }
        return "Alerts at the time you set on Habits events."
    }

    private var reminderAction: String {
        if notifications.authorization == .denied { return "Open Settings" }
        if !notifications.isAuthorized { return "Allow" }
        return notifications.isEnabled ? "Turn off" : "Turn on"
    }

    private func toggleReminders() async {
        if notifications.authorization == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                await UIApplication.shared.open(url)
            }
            return
        }
        if !notifications.isAuthorized {
            await notifications.setEnabled(true, data: store.data, plans: store.appliedPlans, events: calendar.events)
            return
        }
        await notifications.setEnabled(!notifications.isEnabled, data: store.data, plans: store.appliedPlans, events: calendar.events)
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

    private func calendarRow(_ item: GoogleCalendar) -> some View {
        let syncing = calendar.selectedCalendarIds.contains(item.id)
        let isWrite = calendar.writeCalendarId == item.id
        return HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Color(hex: item.backgroundColor) ?? Theme.lime)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.summary)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text)
                Text(calendarModeLabel(syncing: syncing, isWrite: isWrite, canWrite: item.canWrite, isPrimary: item.isPrimary))
                    .font(TypeScale.kicker)
                    .foregroundStyle(isWrite || syncing ? Theme.lime : Theme.quiet)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Button(syncing ? "Sync on" : "Sync off") {
                    Task { await calendar.toggleCalendar(item.id, api: session.api) }
                }
                .font(TypeScale.kicker)
                .foregroundStyle(syncing ? Theme.lime : Theme.muted)
                if item.canWrite {
                    Button(isWrite ? "Writing" : "Write") {
                        Task { await calendar.setWriteCalendar(item.id, api: session.api) }
                    }
                    .font(TypeScale.kicker)
                    .foregroundStyle(isWrite ? Theme.lime : Theme.faint)
                }
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func calendarModeLabel(syncing: Bool, isWrite: Bool, canWrite: Bool, isPrimary: Bool) -> String {
        var parts: [String] = []
        if isPrimary { parts.append("Primary") }
        if syncing && isWrite {
            parts.append("Sync + write")
        } else if syncing {
            parts.append("Sync")
        } else if isWrite {
            parts.append("Write only")
        } else if !canWrite {
            parts.append("Read only")
        } else {
            parts.append("Off")
        }
        return parts.joined(separator: " · ")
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
