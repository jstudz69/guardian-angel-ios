import SwiftUI

struct AssistView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(HealthMetricsStore.self) private var health
    @Environment(AgentChatStore.self) private var chat
    @Environment(PlaidStore.self) private var plaid

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    NightKicker(text: "Intelligence // realtime synthesis", color: Theme.lime)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                Text("Guardian Coach")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(calendar.isConnected
                     ? "Last \(chat.analysisDays) days · \(calendar.selectedCalendars.isEmpty ? "calendar on" : "\(calendar.selectedCalendars.count) calendar\(calendar.selectedCalendars.count == 1 ? "" : "s")")"
                     : "Last \(chat.analysisDays) days · connect calendar in Profile")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                HStack(spacing: 8) {
                    ForEach([7, 30, 90], id: \.self) { days in
                        NightChip(label: "\(days)d", on: chat.analysisDays == days) {
                            chat.analysisDays = days
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            if let error = chat.error {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.coral)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if chat.messages.count <= 1 {
                            VStack(alignment: .leading, spacing: 8) {
                                NightKicker(text: "Suggested queries")
                                ForEach(Array(["Why is spending outrunning income?", "Plan my day", "How is my spending looking?", "Log oatmeal for breakfast"].enumerated()), id: \.offset) { index, prompt in
                                    Button {
                                        Task { await send(prompt) }
                                    } label: {
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(String(format: "%02d", index + 1))
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .foregroundStyle(Theme.lime)
                                            Text(prompt)
                                                .font(.system(size: 14))
                                                .foregroundStyle(Theme.text)
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(12)
                                        .instrumentCard()
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.bottom, 8)
                        }

                        ForEach(chat.messages) { message in
                            bubble(message)
                                .id(message.id)
                        }

                        if chat.isSending {
                            HStack(spacing: 8) {
                                ProgressView().tint(Theme.lime)
                                Text("Thinking…")
                                    .font(TypeScale.body)
                                    .foregroundStyle(Theme.muted)
                            }
                            .id("typing")
                        }
                    }
                    .padding(20)
                }
                .onChange(of: chat.messages.count) { _, _ in
                    scroll(proxy)
                }
                .onChange(of: chat.isSending) { _, _ in
                    scroll(proxy)
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask Guardian anything about your data", text: bindDraft, axis: .vertical)
                    .lineLimit(1 ... 5)
                    .padding(12)
                    .background(Color(red: 19 / 255, green: 18 / 255, blue: 14 / 255))
                    .foregroundStyle(Theme.text)
                    .tint(Theme.lime)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8).stroke(Theme.text.opacity(0.15), lineWidth: 1)
                    }
                Button {
                    Task { await send(chat.draft) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.bg)
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 8).fill(canSend ? Theme.lime : Theme.fill))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            Text("End-to-end link through your signed-in session")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
        }
        .background(Theme.bg)
        .preferredColorScheme(.dark)
    }

    private var canSend: Bool {
        !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !chat.isSending
    }

    private var bindDraft: Binding<String> {
        Binding(get: { chat.draft }, set: { chat.draft = $0 })
    }

    private func send(_ text: String) async {
        await chat.send(
            text,
            data: store.data,
            store: store,
            calendar: calendar,
            health: health.summary,
            plaid: plaid,
            api: session.api
        )
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            if chat.isSending {
                proxy.scrollTo("typing", anchor: .bottom)
            } else if let last = chat.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        let mine = message.role == "user"
        VStack(alignment: mine ? .trailing : .leading, spacing: 8) {
            Text(message.text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(mine ? Theme.fill : Theme.bgRaised)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(mine ? Theme.hairline : Theme.lime.opacity(0.45), lineWidth: 1)
                }
                .frame(maxWidth: 320, alignment: mine ? .trailing : .leading)

            if let date = message.planDate {
                HStack(spacing: 8) {
                    ForEach(["recovery", "balanced", "ambitious"], id: \.self) { intensity in
                        NightAction(label: intensity, solid: intensity == "balanced") {
                            Task {
                                await chat.applyPlan(
                                    intensity: intensity,
                                    date: date,
                                    store: store,
                                    calendar: calendar,
                                    health: health.summary
                                )
                            }
                        }
                    }
                }
            }

            if let actions = message.pendingActions, !actions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    NightKicker(text: "Proposed")
                    ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                        Text(action.summary)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                    HStack(spacing: 8) {
                        NightAction(label: chat.isApplying ? "Applying…" : "Apply", enabled: !chat.isApplying) {
                            Task {
                                await chat.applyActions(
                                    messageId: message.id,
                                    store: store,
                                    calendar: calendar,
                                    health: health.summary,
                                    api: session.api
                                )
                            }
                        }
                        NightAction(label: "Dismiss", solid: false) {
                            chat.dismissActions(messageId: message.id)
                        }
                    }
                }
                .padding(12)
                .overlay { Rectangle().stroke(Theme.hairlineStrong, lineWidth: 1) }
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}
