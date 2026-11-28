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
    @Environment(AppUsageStore.self) private var usage
    @State private var signalsOpen = true
    @State private var todayOpen = true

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
                VStack(alignment: .leading, spacing: 12) {
                    scoreBay(score: score, pillars: pillars)
                    readBay(spent: spent, income: income, budgetPct: budgetPct, openHabits: openHabits, habitsDone: habits.isEmpty ? nil : done == habits.count)
                    signalsHeader
                    if signalsOpen {
                    signalCards(
                        overBudget: overBudget,
                        budgetTotal: budgetTotal,
                        budgetPct: budgetPct,
                        spent: spent,
                        income: income,
                        vsBudget: vsBudget,
                        food: food,
                        foodBlank: foodBlank,
                        habits: habits,
                        done: done,
                        openHabits: openHabits,
                        streak: streak,
                        todayJournals: todayJournals,
                        monthJournals: data.journalEntries.filter { $0.createdAt.prefix(7) == String(today.prefix(7)) }.count
                    )
                    }
                    todayBay(schedule)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 108)
            }
            .refreshable {
                await store.refresh()
                await calendar.refresh(api: session.api)
                await health.push(days: 2)
                await plaid.refresh(api: session.api)
                await usage.refresh(store: store)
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

    private func scoreBay(score: Int?, pillars: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(Theme.lime).frame(width: 6, height: 6)
                    NightKicker(text: "Coach // Telemetry", color: Theme.lime)
                }
                Spacer()
                Text(score == nil ? "NO READ" : "SYS.NOMINAL")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(score.map(String.init) ?? "—")
                        .font(.system(size: 64, weight: .medium))
                        .tracking(-2)
                        .foregroundStyle(Theme.text)
                    Text("/ 100")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    NightKicker(text: "Archetype")
                    Text(archetypeLabel)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.lime)
                }
            }
            NightSegments(filled: score.map { min(10, max(1, $0 / 10)) } ?? max(pillars * 2, pillars == 0 ? 0 : 1))
            HStack {
                Text("\(pillars) of 5 pillars reporting")
                Spacer()
                Text("Target 75")
                    .foregroundStyle(Theme.text)
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .textCase(.uppercase)
            .foregroundStyle(Theme.muted)
        }
        .padding(16)
        .instrumentCard()
    }

    private func readBay(spent: Double, income: Double, budgetPct: Int, openHabits: [DayItem], habitsDone: Bool?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Read of the day", color: Theme.amber)
                Spacer()
                Text(Date.now.formatted(.dateTime.hour().minute()))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
            }
            Text(guidance(spent: spent, income: income, budgetPct: budgetPct, openHabits: openHabits))
                .font(.system(size: 15))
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
            HStack(spacing: 8) {
                if spent > income, income > 0 {
                    StatusBadge(text: "Deficit flag", color: Theme.coral)
                } else if budgetPct >= 100 {
                    StatusBadge(text: "Over budget", color: Theme.coral)
                }
                if habitsDone == true {
                    StatusBadge(text: "Discipline stable", color: Theme.lime)
                } else if habitsDone == false {
                    StatusBadge(text: "Habits open", color: Theme.amber)
                }
            }
        }
        .padding(16)
        .instrumentCard()
    }

    private var signalsHeader: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { signalsOpen.toggle() }
        } label: {
            HStack {
                NightKicker(text: "Critical signals")
                Text("Priority deck")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Theme.fill)
                Spacer()
                NightKicker(text: "Sort: severity")
                Image(systemName: signalsOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .padding(.top, 4)
    }

    private func signalCards(
        overBudget: Bool,
        budgetTotal: Double,
        budgetPct: Int,
        spent: Double,
        income: Double,
        vsBudget: Double,
        food: FoodTotals,
        foodBlank: Int,
        habits: [DayItem],
        done: Int,
        openHabits: [DayItem],
        streak: Int,
        todayJournals: [JournalEntry],
        monthJournals: Int
    ) -> some View {
        VStack(spacing: 8) {
            signalCard(
                mark: overBudget ? "▲" : "●",
                color: overBudget ? Theme.coral : (budgetPct >= 85 ? Theme.amber : Theme.quiet),
                name: "Finance",
                badge: overBudget ? "Alert" : (budgetPct >= 85 ? "Watch" : "Quiet"),
                detail: budgetTotal > 0
                    ? "\(budgetPct)% of budget, \(daysLeftInMonth()) days left"
                    : spent > 0 ? "\(formatDollars(spent)) out, \(formatDollars(income)) in" : "No spending logged yet this period",
                value: overBudget ? formatDollars(vsBudget) : spent > 0 ? formatDollars(spent) : "—",
                delta: income > 0 ? "\(Int(spent / max(income, 1) * 100))% of in" : "no income",
                valueColor: overBudget ? Theme.coral : Theme.text
            ) { onOpenTab(.finance) }

            signalCard(
                mark: "●",
                color: food.count == 0 ? Theme.amber : Theme.lime,
                name: "Nutrition",
                badge: food.count == 0 ? "Mid" : "On track",
                detail: food.count == 0
                    ? "Nothing logged today"
                    : "\(Int(food.calories)) kcal across \(food.count) item\(food.count == 1 ? "" : "s")",
                value: food.count == 0 ? "0" : "\(Int(food.calories))",
                delta: foodBlank > 0 ? "\(foodBlank) gaps" : "on track",
                valueColor: Theme.text
            ) { onOpenTab(.food) }

            signalCard(
                mark: "●",
                color: openHabits.isEmpty ? Theme.lime : Theme.amber,
                name: "Habits",
                badge: habits.isEmpty ? "Empty" : openHabits.isEmpty ? "Done" : "Active",
                detail: habits.isEmpty
                    ? "No habits scheduled today"
                    : openHabits.isEmpty
                        ? "Everything on today’s list is done"
                        : openHabits.prefix(2).map(\.title).joined(separator: " and ") + " open",
                value: habits.isEmpty ? "—" : "\(done) / \(habits.count)",
                delta: streak > 0 ? "\(streak)-day streak" : "no streak",
                valueColor: Theme.text
            ) { onOpenTab(.habits) }

            signalCard(
                mark: "—",
                color: Theme.quiet,
                name: "Journal",
                badge: todayJournals.isEmpty ? "Open" : "Logged",
                detail: todayJournals.first.map { "Today: \($0.moodLabel)" } ?? "No journal entry today",
                value: todayJournals.first?.moodLabel ?? "—",
                delta: "\(monthJournals) this mo",
                valueColor: Theme.text
            ) { onOpenTab(.journal) }

            signalCard(
                mark: healthUrgency.mark,
                color: healthUrgency.color,
                name: "Health",
                badge: health.summary?.connected == true ? "Optimal" : "Open",
                detail: healthDetail,
                value: healthValue,
                delta: health.summary?.connected == true ? "synced" : "connect",
                valueColor: Theme.lime
            ) { onOpenTab(.health) }
        }
    }

    private func signalCard(
        mark: String,
        color: Color,
        name: String,
        badge: String,
        detail: String,
        value: String,
        delta: String,
        valueColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                Text(mark)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 28, height: 28)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.text)
                        StatusBadge(text: badge, color: color == Theme.quiet ? Theme.muted : color)
                    }
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(value)
                        .font(.system(size: 16, weight: .medium, design: .monospaced))
                        .foregroundStyle(valueColor)
                    Text(delta)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.dim)
                }
            }
            .padding(12)
            .instrumentCard()
        }
        .buttonStyle(.plain)
    }

    private func todayBay(_ schedule: [DayItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { todayOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Today")
                    Text("\(schedule.count)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.bg)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.lime))
                    Spacer()
                    NightKicker(text: "Chronological")
                    Image(systemName: todayOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
            }
            .buttonStyle(.plain)
            if todayOpen && schedule.isEmpty {
                Text("Nothing scheduled today. Add a routine in Habits or sync a calendar in Profile.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            } else if todayOpen {
                ForEach(scheduleGroups(schedule)) { group in
                    NightKicker(text: group.title)
                        .padding(.top, 4)
                    ForEach(group.items) { item in
                        Button { onOpenTab(.habits) } label: {
                            if item.kind == "sleep" || item.kind == "relaxation" {
                                Text(spanLine(item))
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(item.completed ? Theme.lime : dayDot(item))
                                        .frame(width: 7, height: 7)
                                    Text(clockGutter(item))
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Theme.dim)
                                    Text(item.title)
                                        .font(.system(size: 15))
                                        .foregroundStyle(item.completed ? Theme.faint : Theme.text)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(rowStatus(item).text)
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .textCase(.uppercase)
                                        .foregroundStyle(rowStatus(item).color)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .instrumentCard()
    }

    private func rowStatus(_ item: DayItem) -> (text: String, color: Color) {
        if let habitId = trackedHabitId(item) {
            return (usage.statusLabel(for: habitId), usage.metTarget(habitId) ? Theme.lime : Theme.amber)
        }
        return (item.completed ? "Done" : kindTag(item), item.completed ? Theme.lime : Theme.muted)
    }

    /// Focus rows collapse to `habitId#start`. The habit id is the part before `#`.
    private func trackedHabitId(_ item: DayItem) -> String? {
        guard item.kind == "routine" || item.kind == "activity" else { return nil }
        let habitId = item.id.split(separator: "#", maxSplits: 1).first.map(String.init) ?? item.id
        return usage.isTracking(habitId) ? habitId : nil
    }

    private func kindTag(_ item: DayItem) -> String {
        switch item.kind {
        case "calendar": "Cal"
        case "focus": "Focus"
        case "routine": "Habit"
        case "activity": "Task"
        case "plan": "Plan"
        default: formatDurationMinutes(item.durationMinutes)
        }
    }

    private var archetypeLabel: String {
        if let archetype = wellness.profile?.archetype, !archetype.isEmpty {
            return archetype
        }
        return "Waiting on you"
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
