import SwiftUI

struct HomeView: View {
    var onOpenProfile: () -> Void
    var onOpenTab: (AppTab) -> Void
    var onAsk: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(HealthMetricsStore.self) private var health
    @Environment(WellnessStore.self) private var wellness
    @Environment(SessionStore.self) private var session
    @Environment(PlaidStore.self) private var plaid

    private var today: String { dateKey() }
    private var range: (start: String, end: String) { lastNDaysRange(30) }

    var body: some View {
        let data = store.data
        let dayItems = buildMyDayItems(from: data, date: today, plan: store.appliedPlans[today], events: calendar.events)
        let schedule = collapsedScheduleItems(dayItems)
        let habits = schedule.filter(\.completable)
        let done = habits.filter(\.completed).count
        let food = dailyFoodTotals(data.foodLogs, date: today)
        let periodTx = data.transactions.filter { inRange($0.date, start: range.start, end: range.end) }
        let spent = plaid.isConnected ? plaid.spend(in: range) : periodTx.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let income = plaid.isConnected ? plaid.income(in: range) : periodTx.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        let budgetTotal = data.budgets.reduce(0) { $0 + $1.monthlyLimit }
        let budgetPct = budgetTotal > 0 ? Int((spent / budgetTotal) * 100) : 0
        let overBudget = budgetTotal > 0 && spent > budgetTotal
        let vsBudget = budgetTotal - spent
        let todayJournals = data.journalEntries.filter { $0.createdAt.prefix(10) == today }
        let foodBlank = blankFoodDaysThisMonth(data.foodLogs.map(\.date), today: today)
        let streak = habitStreak(from: data, today: today)
        let openHabits = habits.filter { !$0.completed }
        let score = wellness.profile?.healthScore
        let pillars = reportingPillars(spent: spent, income: income, food: food, dayItems: dayItems, journals: data.journalEntries, health: health.summary)

        VStack(spacing: 0) {
            NightHeader(
                tab: .home,
                status: wellness.isAnalyzing ? "reading" : store.isLoading ? "loading" : "● synced",
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .bottom, spacing: 16) {
                            Text(score.map(String.init) ?? "—")
                                .font(.system(size: 72, weight: .medium))
                                .tracking(-2)
                                .foregroundStyle(Theme.text)
                            VStack(alignment: .leading, spacing: 5) {
                                NightKicker(text: score == nil ? "no read yet" : "coach", color: Theme.lime)
                                Text(archetypeLabel)
                                    .font(.system(size: 16))
                                    .foregroundStyle(Theme.text.opacity(0.8))
                            }
                            .padding(.bottom, 6)
                        }
                        NightSegments(filled: score.map { min(10, $0 / 10) } ?? pillars * 2)
                        HStack {
                            Text("\(pillars) of 5 pillars reporting")
                            Spacer()
                            Text("Target 75")
                        }
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.dim)
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    VStack(alignment: .leading, spacing: 12) {
                        NightKicker(text: "Read of the day")
                        Text(guidance(spent: spent, income: income, budgetPct: budgetPct, openHabits: openHabits))
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.text.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                        if let error = wellness.lastError, !Self.isOptionalCoachError(error) {
                            Text(error)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.coral)
                        } else if wellness.profile?.localFallback == true {
                            Text("Local read — pull to refresh when the coach is back.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.dim)
                        }
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    HStack {
                        NightKicker(text: "Signals — worst first")
                        Spacer()
                        NightKicker(text: "Δ 30d")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                    NightSignalRow(
                        urgency: overBudget ? .alert : budgetTotal > 0 && budgetPct >= 85 ? .mid : .low,
                        name: "Finance",
                        detail: budgetTotal > 0
                            ? "\(budgetPct)% of budget, \(daysLeftInMonth()) days left"
                            : spent > 0 ? "\(formatDollars(spent)) out, \(formatDollars(income)) in" : "No spending logged yet this period",
                        value: overBudget ? formatDollars(vsBudget) : spent > 0 ? formatDollars(spent) : "—",
                        delta: income > 0 ? "\(Int(spent / max(income, 1) * 100))% of in" : "no income",
                        highlight: overBudget
                    ) { onOpenTab(.finance) }

                    NightSignalRow(
                        urgency: food.count == 0 ? .mid : .low,
                        name: "Nutrition",
                        detail: food.count == 0
                            ? "Nothing logged today"
                            : "\(Int(food.calories)) kcal across \(food.count) item\(food.count == 1 ? "" : "s")",
                        value: food.count == 0 ? "0 kcal" : "\(Int(food.calories)) kcal",
                        delta: foodBlank > 0 ? "\(foodBlank) gaps" : "on track"
                    ) { onOpenTab(.food) }

                    NightSignalRow(
                        urgency: !openHabits.isEmpty ? .mid : .low,
                        name: "Habits",
                        detail: habits.isEmpty
                            ? "No habits scheduled today"
                            : openHabits.isEmpty
                                ? "Everything on today’s list is done"
                                : openHabits.prefix(2).map(\.title).joined(separator: " and ") + " open",
                        value: habits.isEmpty ? "—" : "\(done) / \(habits.count)",
                        delta: streak > 0 ? "\(streak)-day" : "no streak"
                    ) { onOpenTab(.habits) }

                    NightSignalRow(
                        urgency: todayJournals.isEmpty ? .low : .low,
                        name: "Journal",
                        detail: todayJournals.first.map { "Today: \($0.moodLabel)" } ?? "No journal entry today",
                        value: todayJournals.first?.moodLabel ?? "—",
                        delta: "\(data.journalEntries.filter { $0.createdAt.prefix(7) == String(today.prefix(7)) }.count) this mo"
                    ) { onOpenTab(.journal) }

                    NightSignalRow(
                        urgency: healthUrgency,
                        name: "Health",
                        detail: healthDetail,
                        value: healthValue,
                        delta: health.summary?.connected == true ? "synced" : "open"
                    ) { onOpenTab(.health) }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            NightKicker(text: "Today")
                            Spacer()
                            NightKicker(text: schedule.isEmpty ? "clear" : "\(schedule.count)")
                        }
                        if schedule.isEmpty {
                            Text("Nothing scheduled today. Add a routine in Habits or sync a calendar in Profile.")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.muted)
                        } else {
                            ForEach(schedule) { item in
                                Button { onOpenTab(.habits) } label: {
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(dayDot(item))
                                            .frame(width: 7, height: 7)
                                        Text(dayTime(item))
                                            .font(TypeScale.kicker)
                                            .foregroundStyle(Theme.dim)
                                            .frame(width: 88, alignment: .leading)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.system(size: 15))
                                                .foregroundStyle(item.completed ? Theme.faint : Theme.text)
                                                .strikethrough(item.completed)
                                                .lineLimit(1)
                                            Text(daySubtitle(item))
                                                .font(TypeScale.kicker)
                                                .foregroundStyle(Theme.quiet)
                                        }
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(20)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                }
                .padding(.bottom, 88)
            }
            .refreshable {
                await store.refresh()
                await calendar.refresh(api: session.api)
                await health.push(days: 2)
                await plaid.refresh(api: session.api)
                await wellness.refresh(
                    data: store.data,
                    health: health.summary,
                    api: session.api,
                    force: true,
                    bankLinked: plaid.isConnected,
                    plaidTransactions: plaid.transactions
                )
            }
        }
        .background(Theme.bg)
        .task {
            await wellness.refresh(
                data: store.data,
                health: health.summary,
                api: session.api,
                bankLinked: plaid.isConnected,
                plaidTransactions: plaid.transactions
            )
        }
    }

    private var archetypeLabel: String {
        if let archetype = wellness.profile?.archetype, !archetype.isEmpty {
            return archetype.replacingOccurrences(of: " ", with: "\n")
        }
        return "Waiting\non you"
    }

    private var healthUrgency: NightUrgency {
        if let hours = health.summary?.lastNightSleepHours, hours < 6 { return .high }
        if health.summary?.connected != true { return .mid }
        return .low
    }

    private var healthDetail: String {
        if let hours = health.summary?.lastNightSleepHours {
            return String(format: "Last night %.1fh sleep", hours)
        }
        if let steps = health.summary?.today?.steps {
            return "\(Int(steps)) steps today"
        }
        return "Sleep and movement sync from Apple Health"
    }

    private var healthValue: String {
        if let hours = health.summary?.lastNightSleepHours {
            return String(format: "%.1fh", hours)
        }
        if let steps = health.summary?.today?.steps {
            return "\(Int(steps))"
        }
        return "—"
    }

    private func reportingPillars(spent: Double, income: Double, food: FoodTotals, dayItems: [DayItem], journals: [JournalEntry], health: HealthCoachSummary?) -> Int {
        [
            spent > 0 || income > 0,
            food.count > 0 || !store.data.foodLogs.isEmpty,
            dayItems.contains(where: \.completable),
            !journals.isEmpty,
            health?.connected == true,
        ].filter { $0 }.count
    }

    private static func isOptionalCoachError(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("502")
            || text.contains("503")
            || text.contains("expired")
            || text.contains("credit")
            || text.contains("failed to analyze")
            || text.contains("local read")
            || text.contains("timed out")
            || text.contains("timeout")
    }

    private func guidance(spent: Double, income: Double, budgetPct: Int, openHabits: [DayItem]) -> String {
        if let text = wellness.profile?.guidance, !text.isEmpty { return text }
        if spent > income && income > 0 {
            return "Habits may be holding, but spending is outrunning income — \(formatDollars(spent)) out, \(formatDollars(income)) in. Nothing is urgent alone. The pattern is."
        }
        if budgetPct >= 100 {
            return "You’re over budget this period. Cap the loudest category and the month can still land near plan."
        }
        if !openHabits.isEmpty {
            return "\(openHabits.count) habit\(openHabits.count == 1 ? "" : "s") still open today. Finish the evening ones and the streak holds."
        }
        return "Log habits, spending, and a journal entry so Guardian can connect the dots."
    }

    private func dayTime(_ item: DayItem) -> String {
        if let time = item.time, !time.isEmpty { return time }
        if item.kind == "calendar" { return "All day" }
        return "Anytime"
    }

    private func daySubtitle(_ item: DayItem) -> String {
        var parts = [dayKind(item.kind)]
        if item.kind == "calendar", let name = calendar.events.first(where: { $0.id == item.id })?.calendarName, !name.isEmpty {
            parts.append(name)
        } else if let location = item.location, !location.isEmpty {
            parts.append(location)
        }
        return parts.joined(separator: " · ")
    }

    private func dayKind(_ kind: String) -> String {
        switch kind {
        case "activity": "ToDo"
        case "plan": "Plan"
        case "calendar": "Calendar"
        case "routine": "Routine"
        case "focus": "Focus"
        default: kind.capitalized
        }
    }

    private func dayDot(_ item: DayItem) -> Color {
        if item.kind == "calendar" {
            return Color(hex: calendar.events.first { $0.id == item.id }?.backgroundColor) ?? Theme.ice
        }
        if item.completed { return Theme.lime }
        return Theme.faint
    }
}
