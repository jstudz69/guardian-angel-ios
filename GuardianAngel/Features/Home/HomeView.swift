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
                            ForEach(scheduleGroups(schedule)) { group in
                                NightKicker(text: group.title)
                                    .padding(.top, 6)
                                ForEach(group.items) { item in
                                    Button { onOpenTab(.habits) } label: {
                                        if item.kind == "sleep" || item.kind == "relaxation" {
                                            Text(spanLine(item))
                                                .font(.system(size: 14))
                                                .foregroundStyle(Theme.muted)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.vertical, 2)
                                        } else {
                                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                                Text(clockGutter(item))
                                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                                    .foregroundStyle(Theme.dim)
                                                    .frame(width: 84, alignment: .leading)
                                                Circle()
                                                    .fill(dayDot(item))
                                                    .frame(width: 7, height: 7)
                                                    .padding(.bottom, 1)
                                                Text(item.title)
                                                    .font(.system(size: 15))
                                                    .foregroundStyle(item.completed ? Theme.faint : Theme.text)
                                                    .strikethrough(item.completed)
                                                    .lineLimit(1)
                                                Spacer(minLength: 8)
                                                Text(formatDurationMinutes(item.durationMinutes))
                                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                                    .foregroundStyle(Theme.quiet)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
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

    private func scheduleGroups(_ items: [DayItem]) -> [HomeScheduleGroup] {
        var groups: [HomeScheduleGroup] = []
        for item in items {
            let title = scheduleBucket(item)
            if let index = groups.indices.last, groups[index].title == title {
                groups[index].items.append(item)
            } else {
                groups.append(HomeScheduleGroup(id: "\(title)-\(item.id)", title: title, items: [item]))
            }
        }
        return groups
    }

    private func scheduleBucket(_ item: DayItem) -> String {
        guard let start = minutesFromClock(item.time) else { return "Anytime" }
        let hour = start / 60
        if hour < 5 || hour >= 22 { return "Night" }
        if hour < 12 { return "Morning" }
        if hour < 17 { return "Afternoon" }
        return "Evening"
    }

    private func clockGutter(_ item: DayItem) -> String {
        guard let minute = minutesFromClock(item.time) else { return "Anytime" }
        return formatClockLabel(minute)
    }

    private func spanLine(_ item: DayItem) -> String {
        let name = item.kind == "sleep" ? "Asleep" : "Open"
        return "\(name) · \(compactScheduleRange(start: item.time, minutes: item.durationMinutes))"
    }

    /// Drops the first meridiem when both ends share it: "1:00–5:00 PM".
    private func compactScheduleRange(start: String?, minutes: Int?) -> String {
        guard let startMinute = minutesFromClock(start), let minutes, minutes > 0 else {
            return formatScheduleRange(start: start, minutes: minutes)
        }
        let startLabel = formatClockLabel(startMinute)
        let endLabel = formatClockLabel(startMinute + minutes)
        let startMeridiem = startLabel.suffix(2)
        let endMeridiem = endLabel.suffix(2)
        guard startMeridiem == endMeridiem, startLabel.count > 3 else {
            return "\(startLabel)–\(endLabel)"
        }
        return "\(startLabel.dropLast(3))–\(endLabel)"
    }

    private func dayDot(_ item: DayItem) -> Color {
        if item.kind == "calendar" {
            return Color(hex: calendar.events.first { $0.id == item.id }?.backgroundColor) ?? Theme.ice
        }
        if item.kind == "sleep" || item.kind == "break" { return Theme.ice }
        if item.kind == "relaxation" || item.kind == "rest" { return Theme.amber }
        if item.kind == "plan" { return isGoalWorkTitle(item.title) ? Theme.lime : Theme.amber }
        if item.kind == "focus" || item.goalId != nil { return Theme.lime }
        if item.kind == "routine" { return Theme.lime }
        if item.kind == "activity" { return Theme.text.opacity(0.45) }
        return Theme.faint
    }

    private func isGoalWorkTitle(_ title: String) -> Bool {
        let name = title.lowercased()
        return name == "deep work"
            || name == "work on"
            || name.hasPrefix("work on ")
            || name == "more time on"
            || name.hasPrefix("more time on ")
    }
}

private struct HomeScheduleGroup: Identifiable {
    var id: String
    var title: String
    var items: [DayItem]
}
