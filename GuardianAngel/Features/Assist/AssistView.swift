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
            HStack {
                NightKicker(text: "Ask Guardian", color: Theme.lime)
                Spacer()
                Button("Close") { dismiss() }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            HStack(spacing: 8) {
                NightKicker(text: "Analyze")
                ForEach([7, 30, 90], id: \.self) { days in
                    NightChip(label: "\(days) days", on: chat.analysisDays == days) {
                        chat.analysisDays = days
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            Text(calendar.isConnected
                 ? "Last \(chat.analysisDays) days · \(calendar.selectedCalendars.isEmpty ? "calendar on" : "\(calendar.selectedCalendars.count) calendar\(calendar.selectedCalendars.count == 1 ? "" : "s")")"
                 : "Last \(chat.analysisDays) days · connect calendar in Profile")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)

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
                                NightKicker(text: "Try saying")
                    ForEach(["Plan my day", "Plan tomorrow", "Break my goal into little victories", "How is my spending looking?", "Log oatmeal for breakfast"], id: \.self) { prompt in
                                    Button {
                                        Task { await send(prompt) }
                                    } label: {
                                        Text(prompt)
                                            .font(.system(size: 14))
                                            .foregroundStyle(Theme.text)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .overlay { Rectangle().stroke(Theme.hairlineStrong, lineWidth: 1) }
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
                TextField("Ask about spending, meals, or today…", text: bindDraft, axis: .vertical)
                    .lineLimit(1 ... 5)
                    .padding(12)
                    .background(Theme.fill)
                    .foregroundStyle(Theme.text)
                    .tint(Theme.lime)
                Button {
                    Task { await send(chat.draft) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.bg)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(canSend ? Theme.lime : Theme.fill))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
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
                .font(.system(size: 16))
                .foregroundStyle(mine ? Theme.bg : Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(mine ? Theme.lime : Theme.fill)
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
