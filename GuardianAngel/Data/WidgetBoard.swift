import Foundation

/// Writes the same numbers Home shows into the app group the widget reads.
@MainActor
enum WidgetBoard {
    static func publish(
        data: AppData,
        plans: [String: AppliedDayPlan],
        events: [CalendarEvent],
        health: HealthCoachSummary?,
        profile: WellnessProfile?,
        plaidConnected: Bool,
        plaidSpend: Double?,
        plaidIncome: Double?,
        plaidTransactions: [PlaidBankTransaction] = [],
        usage: AppUsageStore,
        days: [HealthDay] = [],
        workouts: [HealthWorkout] = []
    ) {
        let snapshot = make(
            data: data,
            plans: plans,
            events: events,
            health: health,
            profile: profile,
            plaidConnected: plaidConnected,
            plaidSpend: plaidSpend,
            plaidIncome: plaidIncome,
            plaidTransactions: plaidTransactions,
            usage: usage,
            days: days,
            workouts: workouts
        )
        WidgetSnapshotStore.save(snapshot)
        WatchFaceRelay.shared.push(snapshot)
    }

    static func clear() {
        WidgetSnapshotStore.clear()
        WatchFaceRelay.shared.push(nil)
    }

    private static func make(
        data: AppData,
        plans: [String: AppliedDayPlan],
        events: [CalendarEvent],
        health: HealthCoachSummary?,
        profile: WellnessProfile?,
        plaidConnected: Bool,
        plaidSpend: Double?,
        plaidIncome: Double?,
        plaidTransactions: [PlaidBankTransaction],
        usage: AppUsageStore,
        days: [HealthDay],
        workouts: [HealthWorkout]
    ) -> WidgetSnapshot {
        let today = dateKey()
        let range = lastNDaysRange(30)
        let dayItems = buildMyDayItems(from: data, date: today, plan: plans[today], events: events)
        let schedule = collapsedScheduleItems(dayItems)
        let habits = schedule.filter(\.completable)
        let done = habits.filter(\.completed).count
        let openHabits = habits.filter { !$0.completed }
        let food = dailyFoodTotals(data.foodLogs, date: today)
        let periodTx = data.transactions.filter { inRange($0.date, start: range.start, end: range.end) }
        let spent = plaidConnected ? (plaidSpend ?? 0) : periodTx.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let income = plaidConnected ? (plaidIncome ?? 0) : periodTx.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        let budgetTotal = data.budgets.reduce(0) { $0 + $1.monthlyLimit }
        let budgetPct = budgetTotal > 0 ? Int((spent / budgetTotal) * 100) : 0
        let overBudget = budgetTotal > 0 && spent > budgetTotal
        let vsBudget = budgetTotal - spent
        let todayJournals = data.journalEntries.filter { $0.createdAt.prefix(10) == today }
        let monthJournals = data.journalEntries.filter { $0.createdAt.prefix(7) == String(today.prefix(7)) }.count
        let foodBlank = blankFoodDaysThisMonth(data.foodLogs.map(\.date), today: today)
        let streak = habitStreak(from: data, today: today)
        let pillars = [
            spent > 0 || income > 0,
            food.count > 0 || !data.foodLogs.isEmpty,
            dayItems.contains(where: \.completable),
            !data.journalEntries.isEmpty,
            health?.connected == true,
        ].filter { $0 }.count
        let trimmedArchetype = profile?.archetype.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let archetypeLabel = trimmedArchetype.isEmpty ? "Waiting on you" : trimmedArchetype
        let cycle = weekCycle(data: data, plans: plans, events: events, today: today)
        let pick = stakePick(data: data)
        let gap = budgetTotal - spent
        let lines = budgetLines(
            data: data,
            range: range,
            bank: plaidTransactions,
            useBank: plaidConnected && !plaidTransactions.isEmpty
        )

        return WidgetSnapshot(
            day: today,
            score: profile?.healthScore,
            archetype: archetypeLabel,
            pillars: pillars,
            habitsDone: done,
            habitsTotal: habits.count,
            streak: streak,
            signals: [
                financeSignal(overBudget: overBudget, budgetTotal: budgetTotal, budgetPct: budgetPct, spent: spent, income: income, vsBudget: vsBudget),
                foodSignal(food: food, foodBlank: foodBlank),
                habitsSignal(habits: habits, done: done, openHabits: openHabits, streak: streak),
                journalSignal(todayJournals: todayJournals, monthJournals: monthJournals),
                healthSignal(health),
            ],
            rows: rows(from: schedule, usage: usage),
            face: faceBoard(
                schedule: schedule,
                done: done,
                total: habits.count,
                budgetTotal: budgetTotal,
                budgetPct: budgetPct,
                proteinG: food.proteinG,
                eatenKcal: food.calories,
                health: health,
                days: days,
                workouts: workouts,
                today: today
            ),
            weekDone: cycle.done,
            weekTotal: cycle.total,
            stake: pick.map {
                WidgetStake(
                    amount: stakeMoney($0.cents),
                    daysLeft: $0.daysLeft,
                    locked: $0.locked,
                    title: $0.title
                )
            },
            spend: WidgetSpend(
                percent: budgetTotal > 0 ? Int((spent / budgetTotal) * 100) : 0,
                hasCap: budgetTotal > 0,
                over: overBudget,
                watch: budgetTotal > 0 && !overBudget && budgetPct >= 85,
                spent: formatDollars(spent),
                limit: budgetTotal > 0 ? formatDollars(budgetTotal) : "—",
                delta: budgetTotal > 0 ? "\(formatDollars(gap)) \(gap >= 0 ? "LEFT" : "OVER")" : formatDollars(spent),
                pace: paceLabel(spent: spent, budget: budgetTotal)
            ),
            commitment: commitment(data: data, pick: pick),
            budgets: lines
        )
    }

    private static func faceBoard(
        schedule: [DayItem],
        done: Int,
        total: Int,
        budgetTotal: Double,
        budgetPct: Int,
        proteinG: Double,
        eatenKcal: Double,
        health: HealthCoachSummary?,
        days: [HealthDay],
        workouts: [HealthWorkout],
        today: String
    ) -> WatchFaceBoard {
        let minute = WidgetDay.minute(.now)
        let open = schedule.filter { $0.completable && !$0.completed }
        let ranked = open.sorted { lhs, rhs in
            (minutesFromClock(lhs.time) ?? 24 * 60) < (minutesFromClock(rhs.time) ?? 24 * 60)
        }
        let later = ranked.filter { (minutesFromClock($0.time) ?? -1) >= minute }
        let next = later.first ?? ranked.first
        let nextMinute = next.flatMap { minutesFromClock($0.time) }
        let reading = HealthReadingBuilder.build(
            days: days,
            workouts: workouts,
            connected: health?.connected == true || !days.isEmpty
        )
        return WatchFaceBoard(
            tasksDone: done,
            tasksTotal: total,
            nextTitle: next?.title ?? "",
            nextTime: nextMinute.map(clockFromMinutes) ?? "",
            budgetPct: budgetPct,
            hasBudget: budgetTotal > 0,
            proteinG: proteinG,
            proteinGoalG: MacroGoals.proteinG,
            strainPct: reading.strainPct,
            sleepPct: reading.sleepScorePct,
            recoveryPct: reading.recoveryPct,
            strainTargetPct: reading.targetStrainPct,
            eatenKcal: Int(eatenKcal.rounded()),
            calorieGoal: Int(MacroGoals.calories.rounded())
        )
    }

    private static func financeSignal(
        overBudget: Bool,
        budgetTotal: Double,
        budgetPct: Int,
        spent: Double,
        income: Double,
        vsBudget: Double
    ) -> WidgetSignal {
        WidgetSignal(
            id: "finance",
            name: "Finance",
            badge: overBudget ? "Alert" : (budgetPct >= 85 ? "Watch" : "Quiet"),
            detail: budgetTotal > 0
                ? "\(budgetPct)% of budget, \(daysLeftInMonth()) days left"
                : spent > 0 ? "\(formatDollars(spent)) out, \(formatDollars(income)) in" : "No spending logged yet this period",
            value: overBudget ? formatDollars(vsBudget) : spent > 0 ? formatDollars(spent) : "—",
            delta: income > 0 ? "\(Int(spent / max(income, 1) * 100))% of in" : "no income",
            mark: overBudget ? "▲" : "●",
            tone: overBudget ? "coral" : (budgetPct >= 85 ? "amber" : "quiet"),
            valueTone: overBudget ? "coral" : "text"
        )
    }

    private static func foodSignal(food: FoodTotals, foodBlank: Int) -> WidgetSignal {
        WidgetSignal(
            id: "food",
            name: "Nutrition",
            badge: food.count == 0 ? "Mid" : "On track",
            detail: food.count == 0
                ? "Nothing logged today"
                : "\(Int(food.calories)) kcal across \(food.count) item\(food.count == 1 ? "" : "s")",
            value: food.count == 0 ? "0" : "\(Int(food.calories))",
            delta: foodBlank > 0 ? "\(foodBlank) gaps" : "on track",
            mark: "●",
            tone: food.count == 0 ? "amber" : "lime",
            valueTone: "text"
        )
    }

    private static func habitsSignal(habits: [DayItem], done: Int, openHabits: [DayItem], streak: Int) -> WidgetSignal {
        WidgetSignal(
            id: "habits",
            name: "Habits",
            badge: habits.isEmpty ? "Empty" : openHabits.isEmpty ? "Done" : "Active",
            detail: habits.isEmpty
                ? "No habits scheduled today"
                : openHabits.isEmpty
                    ? "Everything on today’s list is done"
                    : openHabits.prefix(2).map(\.title).joined(separator: " and ") + " open",
            value: habits.isEmpty ? "—" : "\(done)/\(habits.count)",
            delta: streak > 0 ? "\(streak)-day streak" : "no streak",
            mark: "●",
            tone: openHabits.isEmpty ? "lime" : "amber",
            valueTone: "text"
        )
    }

    private static func journalSignal(todayJournals: [JournalEntry], monthJournals: Int) -> WidgetSignal {
        WidgetSignal(
            id: "journal",
            name: "Journal",
            badge: todayJournals.isEmpty ? "Open" : "Logged",
            detail: todayJournals.first.map { "Today: \($0.moodLabel)" } ?? "No journal entry today",
            value: todayJournals.first?.moodLabel ?? "—",
            delta: "\(monthJournals) this mo",
            mark: "—",
            tone: "quiet",
            valueTone: "text"
        )
    }

    private static func healthSignal(_ health: HealthCoachSummary?) -> WidgetSignal {
        let tone: String
        let mark: String
        if let hours = health?.lastNightSleepHours, hours < 6 {
            tone = "lime"
            mark = "▲"
        } else if health?.connected != true {
            tone = "amber"
            mark = "●"
        } else {
            tone = "quiet"
            mark = "—"
        }
        return WidgetSignal(
            id: "health",
            name: "Health",
            badge: health?.connected == true ? "Optimal" : "Open",
            detail: healthDetail(health),
            value: healthValue(health),
            delta: health?.connected == true ? "synced" : "connect",
            mark: mark,
            tone: tone,
            valueTone: "lime"
        )
    }

    private static func healthDetail(_ health: HealthCoachSummary?) -> String {
        if let hours = health?.lastNightSleepHours {
            return String(format: "Last night %.1fh sleep", hours)
        }
        if let steps = health?.today?.steps {
            return "\(Int(steps)) steps today"
        }
        return "Sleep and movement sync from Apple Health"
    }

    private static func healthValue(_ health: HealthCoachSummary?) -> String {
        if let hours = health?.lastNightSleepHours {
            return String(format: "%.1fh", hours)
        }
        if let steps = health?.today?.steps {
            return "\(Int(steps))"
        }
        return "—"
    }

    private static func rows(from schedule: [DayItem], usage: AppUsageStore) -> [WidgetScheduleRow] {
        let quiet: Set<String> = ["sleep", "relaxation", "break", "rest"]
        let actionable = schedule.filter { !quiet.contains($0.kind) }
        let source = actionable.isEmpty ? schedule : actionable
        return source.prefix(16).map { item in
            let start = minutesFromClock(item.time)
            let end = start.map { $0 + max(item.durationMinutes ?? 15, 1) }
            let tracked = trackedHabitId(item, usage: usage)
            let status: String
            let tone: String
            if let tracked {
                let minutes = usage.minutesByHabit[tracked] ?? 0
                let target = usage.targetMinutes(tracked)
                status = target.map { "\(minutes)/\($0)" } ?? "\(minutes)m"
                tone = usage.metTarget(tracked) ? "lime" : "amber"
            } else {
                status = kindTag(item)
                tone = item.completed ? "lime" : dotTone(item)
            }
            return WidgetScheduleRow(
                id: item.identity,
                time: start.map(formatClockLabel) ?? "Anytime",
                title: item.title,
                status: status,
                completed: item.completed,
                tone: tone,
                startMinute: start,
                endMinute: end,
                durationMinutes: item.durationMinutes
            )
        }
    }

    private static func trackedHabitId(_ item: DayItem, usage: AppUsageStore) -> String? {
        guard item.kind == "routine" || item.kind == "activity" else { return nil }
        let habitId = item.id.split(separator: "#", maxSplits: 1).first.map(String.init) ?? item.id
        return usage.isTracking(habitId) ? habitId : nil
    }

    private static func kindTag(_ item: DayItem) -> String {
        switch item.kind {
        case "calendar": "Cal"
        case "focus": "Focus"
        case "routine": "Habit"
        case "activity": "Task"
        case "plan": "Plan"
        default: formatDurationMinutes(item.durationMinutes)
        }
    }

    private static func dotTone(_ item: DayItem) -> String {
        if item.kind == "calendar" || item.kind == "sleep" || item.kind == "break" { return "ice" }
        if item.kind == "relaxation" || item.kind == "rest" { return "amber" }
        if item.kind == "plan" { return isGoalWorkTitle(item.title) ? "lime" : "amber" }
        if item.kind == "focus" || item.goalId != nil || item.kind == "routine" { return "lime" }
        if item.kind == "activity" { return "faint" }
        return "faint"
    }

    private static func isGoalWorkTitle(_ title: String) -> Bool {
        let name = title.lowercased()
        return name == "deep work"
            || name == "work on"
            || name.hasPrefix("work on ")
            || name == "more time on"
            || name.hasPrefix("more time on ")
    }

    private struct StakePick {
        var title: String
        var cents: Int
        var daysLeft: Int?
        var locked: Bool
        var proof: String
        var goalId: String?
    }

    /// Locked stakes first. The amount is the escrow total; the title is the lock that ends soonest.
    private static func stakePick(data: AppData) -> StakePick? {
        struct Item {
            var title: String
            var stake: StakeCommitment
            var goalId: String?
        }
        var items: [Item] = []
        for goal in data.goals {
            if let stake = goal.stake { items.append(Item(title: goal.title, stake: stake, goalId: goal.id)) }
        }
        for habit in data.habits {
            if let stake = habit.stake { items.append(Item(title: habit.name, stake: stake, goalId: habit.goalId)) }
        }
        for activity in data.activities {
            if let stake = activity.stake { items.append(Item(title: activity.title, stake: stake, goalId: activity.goalId)) }
        }
        guard !items.isEmpty else { return nil }
        let locked = items.filter { $0.stake.isLocked() }
        let pool = locked.isEmpty ? items : locked
        let soonest = pool.min { lhs, rhs in
            (daysUntil(lhs.stake.lockedUntil) ?? 9_999) < (daysUntil(rhs.stake.lockedUntil) ?? 9_999)
        } ?? pool[0]
        return StakePick(
            title: soonest.title,
            cents: pool.reduce(0) { $0 + $1.stake.stakeCents },
            daysLeft: daysUntil(soonest.stake.lockedUntil),
            locked: soonest.stake.isLocked(),
            proof: soonest.stake.proofLine,
            goalId: soonest.goalId
        )
    }

    private static func commitment(data: AppData, pick: StakePick?) -> WidgetCommitment? {
        let goal = pick?.goalId.flatMap { id in data.goals.first { $0.id == id } }
            ?? data.goals.first { $0.stake != nil && $0.title == pick?.title }
            ?? data.goals.first { !$0.completed && $0.stake != nil }
            ?? data.goals.first { !$0.completed }
        guard let goal else {
            guard let pick else { return nil }
            let total = StakeCommitment.lockDays
            let left = pick.daysLeft ?? total
            return WidgetCommitment(
                title: pick.title,
                done: min(total, max(0, total - left)),
                total: total,
                target: pick.proof,
                daysLeft: pick.daysLeft
            )
        }
        let done: Int
        let total: Int
        if let plan = data.goalPlans.first(where: { $0.id == goal.id }), !plan.steps.isEmpty {
            done = plan.completedCount
            total = plan.steps.count
        } else if !goal.subgoals.isEmpty {
            done = goal.subgoals.filter(\.done).count
            total = goal.subgoals.count
        } else if let target = goal.targetValue, target > 0 {
            done = Int(goal.currentValue.rounded())
            total = max(1, Int(target.rounded()))
        } else {
            let span = StakeCommitment.lockDays
            let left = pick?.daysLeft ?? span
            done = min(span, max(0, span - left))
            total = span
        }
        let project = goal.project?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let note = goal.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let targetLine: String
        if !project.isEmpty {
            targetLine = "Target: \(project)"
        } else if let pick, !pick.proof.isEmpty {
            targetLine = pick.proof
        } else if !note.isEmpty {
            targetLine = note
        } else {
            targetLine = "Open commitment"
        }
        let days = pick?.daysLeft ?? goal.dueDate.flatMap { daysUntil($0) }
        return WidgetCommitment(title: goal.title, done: done, total: total, target: targetLine, daysLeft: days)
    }

    private static func weekCycle(
        data: AppData,
        plans: [String: AppliedDayPlan],
        events: [CalendarEvent],
        today: String
    ) -> (done: Int, total: Int) {
        let date = parseDateKey(today) ?? Date()
        let weekday = Calendar.current.component(.weekday, from: date)
        let start = addDays(today, -(weekday - 1))
        var done = 0
        for offset in 0 ..< 7 {
            let key = addDays(start, offset)
            guard key <= today else { continue }
            let items = collapsedScheduleItems(
                buildMyDayItems(from: data, date: key, plan: plans[key], events: events)
            ).filter(\.completable)
            if !items.isEmpty, items.allSatisfy(\.completed) { done += 1 }
        }
        return (done, 7)
    }

    private static func paceLabel(spent: Double, budget: Double, now: Date = Date()) -> String {
        guard budget > 0 else { return "NO CAP" }
        let calendar = Calendar.current
        let day = max(1, calendar.component(.day, from: now))
        let length = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let gap = spent / Double(day) - budget / Double(length)
        let sign = gap >= 0 ? "+" : "−"
        return "PACE: \(sign)\(formatDollars(abs(gap)))/DAY VS TARGET"
    }

    private static func budgetLines(
        data: AppData,
        range: (start: String, end: String),
        bank: [PlaidBankTransaction],
        useBank: Bool
    ) -> [WidgetBudgetLine] {
        var spentByCategory: [String: Double] = [:]
        if useBank {
            for tx in bank where !tx.isIncome {
                let category = mapPlaidCategory(tx.category)
                spentByCategory[category, default: 0] += tx.dollars
            }
        } else {
            for tx in data.transactions where !tx.isIncome && inRange(tx.date, start: range.start, end: range.end) {
                if let split = data.transactionSplits.first(where: { $0.id == tx.id }), !split.allocations.isEmpty {
                    for allocation in split.allocations {
                        spentByCategory[allocation.category, default: 0] += allocation.amount
                    }
                } else {
                    spentByCategory[tx.category, default: 0] += tx.amount
                }
            }
        }
        let limits = Dictionary(data.budgets.map { ($0.category, $0.monthlyLimit) }, uniquingKeysWith: { _, latest in latest })
        let rows: [(id: String, spent: Double, limit: Double)] = Set(spentByCategory.keys).union(limits.keys)
            .filter { $0 != SpendCategory.income.rawValue }
            .map { id in (id, spentByCategory[id] ?? 0, limits[id] ?? 0) }
            .filter { $0.spent > 0 || $0.limit > 0 }
            .sorted { lhs, rhs in
                if lhs.spent != rhs.spent { return lhs.spent > rhs.spent }
                return lhs.id < rhs.id
            }
        let top = Array(rows.prefix(4))
        let total = top.reduce(0) { $0 + $1.spent }
        return top.map { row in
            let percent = row.limit > 0 ? Int((row.spent / row.limit) * 100) : 0
            let tone: String
            let mark: String
            if row.limit <= 0 {
                tone = "muted"
                mark = "—"
            } else if percent > 110 {
                tone = "coral"
                mark = "▲"
            } else if percent > 100 {
                tone = "amber"
                mark = "▲"
            } else if percent == 100 {
                tone = "muted"
                mark = "—"
            } else {
                tone = "lime"
                mark = "●"
            }
            return WidgetBudgetLine(
                id: row.id,
                name: categoryLabel(row.id, custom: data.customCategories),
                spentLabel: formatDollars(row.spent),
                limitLabel: row.limit > 0 ? formatDollars(row.limit) : "—",
                percent: percent,
                tone: tone,
                mark: mark,
                share: total > 0 ? row.spent / total : 0
            )
        }
    }

    nonisolated private static func daysUntil(_ raw: String, now: Date = Date()) -> Int? {
        let until: Date?
        if raw.contains("T") {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            until = fractional.date(from: raw) ?? plain.date(from: raw)
        } else {
            until = parseDateKey(raw)
        }
        guard let until else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: until)
        ).day ?? 0
        return max(0, days)
    }
}
