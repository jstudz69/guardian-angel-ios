import Foundation

enum CoachContext {
    static let supportedActions = [
        "set_budget",
        "create_routine",
        "add_transaction",
        "create_journal",
        "log_habit",
        "create_category",
        "reclassify_transactions",
        "log_food",
        "create_calendar_event",
        "apply_day_plan",
        "create_goal_plan",
    ]

    static func appSummary(
        data: AppData,
        analysisDays: Int,
        calendarConnected: Bool,
        events: [CalendarEvent],
        health: HealthCoachSummary?,
        appliedPlans: [String: AppliedDayPlan],
        bankLinked: Bool = false,
        plaidTransactions: [PlaidBankTransaction] = []
    ) -> AgentAppSummary {
        let range = lastNDaysRange(analysisDays)
        let period: [PeriodMoney] = bankLinked
            ? plaidTransactions
                .filter { !$0.pending && inRange($0.date, start: range.start, end: range.end) }
                .map { PeriodMoney(from: $0, data: data) }
            : data.transactions
                .filter { inRange($0.date, start: range.start, end: range.end) }
                .map { PeriodMoney(from: $0, data: data) }
        let spend = period.filter { !$0.isIncome }
        let incomeTx = period.filter(\.isIncome)
        let income = incomeTx.reduce(0) { $0 + $1.amount }
        let totalSpend = spend.reduce(0) { $0 + $1.amount }

        let categories = categoryOptions(data)
        let spendRows = categories.filter { $0.value != "income" }.map { option -> AgentSpendRow in
            let spent = spend.filter { $0.category == option.value }.reduce(0) { $0 + $1.amount }
            let budget = data.budgets.first { $0.category == option.value }?.monthlyLimit
            let pctBudget = budget.map { $0 > 0 ? Int((spent / $0) * 100) : 0 }
            let pctIncome = income > 0 ? Int((spent / income) * 100) : nil
            let tone: String
            let label: String
            if let pctBudget {
                if pctBudget > 100 {
                    tone = "danger"
                    label = "Over budget"
                } else if pctBudget >= 85 {
                    tone = "warning"
                    label = "Close to limit"
                } else {
                    tone = "success"
                    label = "On track"
                }
            } else if spent > 0 {
                tone = "muted"
                label = "No limit"
            } else {
                tone = "muted"
                label = "Quiet"
            }
            return AgentSpendRow(
                category: option.value,
                label: option.label,
                spent: spent,
                budget: budget,
                budgetSource: budget == nil ? "none" : "user",
                pctOfBudget: pctBudget,
                pctOfIncome: pctIncome,
                statusTone: tone,
                statusLabel: label
            )
        }

        let warnings = spendRows.compactMap { row -> String? in
            if let pct = row.pctOfBudget, pct > 100 {
                return "\(row.label) is over budget (\(pct)% of \(row.budget.map { formatDollars($0) } ?? "limit")) — spent \(formatDollars(row.spent))."
            }
            if let pct = row.pctOfBudget, pct >= 85 {
                return "\(row.label) is close to its budget (\(pct)%) — \(formatDollars(row.spent)) spent."
            }
            return nil
        }

        let recentSource: [PeriodMoney] = bankLinked
            ? plaidTransactions.filter { !$0.pending }.prefix(12).map { PeriodMoney(from: $0, data: data) }
            : data.transactions.prefix(12).map { PeriodMoney(from: $0, data: data) }

        return AgentAppSummary(
            monthKey: String(dateKey().prefix(7)),
            budgets: data.budgets.map { AgentBudget(category: $0.category, monthlyLimit: $0.monthlyLimit, note: $0.note) },
            routines: data.habits.map {
                AgentRoutine(name: $0.name, repeat: $0.repeat.rawValue, repeatWeekday: $0.repeatWeekday, time: $0.time, period: $0.period, durationMinutes: $0.durationMinutes, location: $0.location)
            },
            recentTransactions: recentSource.map {
                AgentTransaction(description: $0.name, amount: $0.amount, category: $0.category, isIncome: $0.isIncome, date: $0.date)
            },
            categories: categories,
            canCreateCategories: true,
            supportedActions: supportedActions,
            calendarConnected: calendarConnected,
            upcomingEvents: events.prefix(20).map {
                AgentEvent(
                    summary: $0.summary,
                    start: $0.start,
                    end: $0.end,
                    location: $0.location,
                    allDay: $0.allDay,
                    calendarName: $0.calendarName
                )
            },
            health: health,
            todaySchedule: daySchedule(data, date: dateKey(), applied: appliedPlans[dateKey()], events: events),
            tomorrowSchedule: daySchedule(data, date: addDays(dateKey(), 1), applied: appliedPlans[addDays(dateKey(), 1)], events: events),
            financeAnalysis: AgentFinanceAnalysis(
                analysisDays: analysisDays,
                periodLabel: "Last \(analysisDays) days",
                periodStart: range.start,
                periodEnd: range.end,
                income: income,
                totalSpend: totalSpend,
                bankLinked: bankLinked,
                categories: spendRows,
                warnings: warnings,
                topTransactions: spend.sorted { $0.amount > $1.amount }.prefix(12).map(\.asBank),
                recentTransactions: period.sorted { $0.date > $1.date }.prefix(50).map(\.asBank),
                incomeTransactions: incomeTx.sorted { $0.date > $1.date }.prefix(30).map(\.asBank),
                transactionCount: spend.count,
                incomeTransactionCount: incomeTx.count
            )
        )
    }

    static func wellnessSnapshot(
        data: AppData,
        health: HealthCoachSummary?,
        bankLinked: Bool = false,
        plaidTransactions: [PlaidBankTransaction] = []
    ) -> WellnessSnapshot {
        let month = String(dateKey().prefix(7))
        let prior = priorMonthKey()
        let monthTx: [PeriodMoney] = bankLinked
            ? plaidTransactions.filter { !$0.pending && $0.date.hasPrefix(month) }.map { PeriodMoney(from: $0, data: data) }
            : data.transactions.filter { $0.date.hasPrefix(month) }.map { PeriodMoney(from: $0, data: data) }
        let spent = monthTx.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let income = monthTx.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        let priorSpent: Double = bankLinked
            ? plaidTransactions.filter { !$0.pending && $0.date.hasPrefix(prior) && !$0.isIncome }.reduce(0) { $0 + $1.dollars }
            : data.transactions.filter { $0.date.hasPrefix(prior) && !$0.isIncome }.reduce(0) { $0 + $1.amount }

        let catSpend = SpendCategory.allCases.filter { $0 != .income }.compactMap { cat -> WellnessCatSpend? in
            let amount = monthTx.filter { !$0.isIncome && $0.category == cat.rawValue }.reduce(0) { $0 + $1.amount }
            guard amount > 0 else { return nil }
            return WellnessCatSpend(cat: cat.label, amount: amount.rounded(), pctOfSpend: spent > 0 ? Int((amount / spent) * 100) : 0)
        }

        let budgets = data.budgets.map { budget -> WellnessBudgetRow in
            let amount = monthTx.filter { !$0.isIncome && $0.category == budget.category }.reduce(0) { $0 + $1.amount }
            let pct = budget.monthlyLimit > 0 ? Int((amount / budget.monthlyLimit) * 100) : 0
            return WellnessBudgetRow(cat: categoryLabel(budget.category, custom: data.customCategories), spent: amount.rounded(), limit: budget.monthlyLimit.rounded(), pct: pct, overBudget: amount > budget.monthlyLimit)
        }

        let largest = monthTx.filter { !$0.isIncome }.sorted { $0.amount > $1.amount }.prefix(5).map {
            WellnessExpense(description: $0.name, amount: $0.amount.rounded(), cat: categoryLabel($0.category, custom: data.customCategories), date: $0.date)
        }

        let finance = WellnessFinance(
            monthSpent: spent.rounded(),
            monthIncome: income.rounded(),
            netCashflow: (income - spent).rounded(),
            savingsRate: income > 0 ? Int(((income - spent) / income) * 100) : nil,
            txnCount: monthTx.count,
            spendVsPriorMonth: priorSpent > 0 ? Int(((spent - priorSpent) / priorSpent) * 100) : nil,
            categories: catSpend,
            budgets: budgets,
            largestExpenses: Array(largest)
        )

        let today = dateKey()
        let cutoff7 = addDays(today, -6)
        let cutoff30 = addDays(today, -29)
        let journalSorted = data.journalEntries.sorted { $0.createdAt > $1.createdAt }
        let journal7 = journalSorted.filter { String($0.createdAt.prefix(10)) >= cutoff7 }
        let journal30 = journalSorted.filter { String($0.createdAt.prefix(10)) >= cutoff30 }
        let avg7 = averageMood(journal7)
        let avg30 = averageMood(journal30)

        var weekly: [WellnessWeekMood] = []
        for week in 0 ..< 4 {
            let start = addDays(today, -(week * 7 + 6))
            let end = addDays(today, -(week * 7))
            let entries = journal30.filter {
                let day = String($0.createdAt.prefix(10))
                return day >= start && day <= end
            }
            if let avg = averageMood(entries) {
                weekly.append(WellnessWeekMood(week: "W-\(week + 1)", avgMood: (avg * 10).rounded() / 10, entries: entries.count))
            }
        }

        let journal = WellnessJournal(
            entryCount: data.journalEntries.count,
            avgMood7d: avg7.map { ($0 * 10).rounded() / 10 },
            avgMood30d: avg30.map { ($0 * 10).rounded() / 10 },
            moodTrend: moodTrend(avg7, avg30),
            moodVolatility: moodVolatility(journal30.map(\.mood)),
            linkedReflections: 0,
            financeReflectionCount: 0,
            behaviorReflectionCount: 0,
            dualReflectionCount: 0,
            weeklyMood: weekly,
            recentEntries: journalSorted.prefix(4).map {
                WellnessJournalEntry(
                    date: String($0.createdAt.prefix(10)),
                    mood: $0.mood,
                    moodLabel: $0.moodLabel,
                    title: truncate($0.title.isEmpty ? "Untitled" : $0.title, 48),
                    snippet: truncate($0.body, 120)
                )
            }
        )

        let items = data.habits.map { habit -> WellnessHabitItem in
            var weekMinutes = 0
            var daysLogged = 0
            for offset in 0 ..< 7 {
                let day = addDays(today, -offset)
                let done = data.dayCompletions.contains { $0.kind == "routine" && $0.refId == habit.id && $0.date == day }
                let mins = done ? (habit.durationMinutes ?? 0) : 0
                weekMinutes += mins
                if done { daysLogged += 1 }
            }
            let todayDone = data.dayCompletions.contains { $0.kind == "routine" && $0.refId == habit.id && $0.date == today }
            return WellnessHabitItem(
                name: habit.name,
                type: habit.type.rawValue,
                todayMinutes: todayDone ? (habit.durationMinutes ?? 0) : 0,
                weekMinutes: weekMinutes,
                daysLoggedThisWeek: daysLogged,
                overTarget: habit.type == .negative && daysLogged >= 4,
                weekAvgMinutes: Int((Double(weekMinutes) / 7).rounded())
            )
        }

        let loggedToday = data.habits.filter { habit in
            data.dayCompletions.contains { $0.kind == "routine" && $0.refId == habit.id && $0.date == today }
        }.count
        let consistency = data.habits.isEmpty ? 0.0 : items.reduce(0.0) { $0 + Double($1.daysLoggedThisWeek) / 7 } / Double(data.habits.count)

        let habits = WellnessHabits(
            defined: data.habits.count,
            positiveCount: data.habits.filter { $0.type == .positive }.count,
            negativeCount: data.habits.filter { $0.type == .negative }.count,
            loggedToday: loggedToday,
            overTargetToday: items.filter(\.overTarget).count,
            weeklyConsistency: (consistency * 100).rounded() / 100,
            totalMinutesThisWeek: items.reduce(0) { $0 + $1.weekMinutes },
            items: Array(items.prefix(10))
        )

        let goals = WellnessGoals(
            active: data.goals.filter { !$0.completed }.count,
            completed: data.goals.filter(\.completed).count,
            activeGoals: data.goals.filter { !$0.completed }.prefix(8).map { goal in
                WellnessGoalRow(
                    title: goal.title,
                    source: "manual",
                    progress: goal.targetValue.map { "\(Int(goal.currentValue))/\(Int($0))" } ?? "\(Int(goal.currentValue))"
                )
            }
        )

        let healthSection: WellnessHealth? = {
            guard health?.connected == true else { return nil }
            return WellnessHealth(
                daysReporting: health?.daysReporting ?? 0,
                lastNightSleepHours: health?.lastNightSleepHours,
                avgSleepHours7d: health?.avg7?.sleepAsleepHours,
                avgSteps7d: health?.avg7?.steps,
                avgExerciseMinutes7d: health?.avg7?.exerciseMinutes,
                avgRestingHr7d: health?.avg7?.restingHeartRate,
                todaySteps: health?.today?.steps,
                workouts7d: health?.workouts7d ?? 0,
                flags: health?.flags ?? []
            )
        }()

        var connections: [WellnessConnection] = []
        let lowMood = (avg7 ?? 5) <= 2.5
        let stressedMood = (avg7 ?? 5) <= 3
        if lowMood && budgets.contains(where: { $0.overBudget || $0.pct >= 80 }) {
            connections.append(WellnessConnection(pillars: ["finance", "journal"], signal: "Mood has been low while money feels tight or budgets are getting stretched.", severity: "concern"))
        }
        if journal.moodTrend == "declining", let vs = finance.spendVsPriorMonth, vs > 15 {
            connections.append(WellnessConnection(pillars: ["finance", "journal"], signal: "Spending picked up compared to last month while mood has been sliding.", severity: "concern"))
        }
        if journal.moodTrend == "improving" && habits.weeklyConsistency >= 0.6 {
            connections.append(WellnessConnection(pillars: ["habits", "journal"], signal: "Mood is looking up and you have been showing up for your habits this week.", severity: "positive"))
        }
        if let healthSection {
            let shortSleep = healthSection.flags.contains("short_sleep") || (healthSection.lastNightSleepHours ?? 8) < 6
            if shortSleep && stressedMood {
                connections.append(WellnessConnection(pillars: ["health", "journal"], signal: "Sleep ran short last night and mood has been low — recovery is probably doing some of the talking.", severity: "concern"))
            }
        }

        let core = WellnessSnapshot(
            fingerprint: "",
            finance: finance,
            journal: journal,
            habits: habits,
            goals: goals,
            connections: Array(connections.prefix(8)),
            health: healthSection
        )
        return WellnessSnapshot(
            fingerprint: fingerprint(core),
            finance: finance,
            journal: journal,
            habits: habits,
            goals: goals,
            connections: core.connections,
            health: healthSection
        )
    }

    static func snapshotHasSignal(_ snapshot: WellnessSnapshot) -> Bool {
        snapshot.finance.txnCount > 0
            || snapshot.journal.entryCount > 0
            || snapshot.habits.defined > 0
            || (snapshot.health?.daysReporting ?? 0) > 0
    }

    static func localProfile(from snapshot: WellnessSnapshot) -> WellnessProfile {
        let financeScore: Int = {
            if snapshot.finance.txnCount == 0 { return 45 }
            if let savings = snapshot.finance.savingsRate { return min(92, max(28, 55 + savings / 3)) }
            return snapshot.finance.netCashflow >= 0 ? 68 : 42
        }()
        let mentalScore: Int = {
            guard let mood = snapshot.journal.avgMood7d else { return snapshot.journal.entryCount > 0 ? 58 : 48 }
            return min(92, max(28, Int((mood / 5) * 80 + 10)))
        }()
        let habitScore: Int = {
            if snapshot.habits.defined == 0 { return 48 }
            return min(92, max(30, Int(snapshot.habits.weeklyConsistency * 80 + 12)))
        }()
        let healthScore: Int = {
            var scores = [financeScore, mentalScore, habitScore]
            if let hours = snapshot.health?.lastNightSleepHours {
                scores.append(hours >= 7 ? 78 : hours >= 6 ? 62 : 44)
            }
            return min(95, max(30, scores.reduce(0, +) / scores.count))
        }()
        let guidance: String = {
            if let first = snapshot.connections.first?.signal, !first.isEmpty { return first }
            if snapshot.finance.budgets.contains(where: \.overBudget) {
                return "A category is already over its limit. Cap the loudest one and the month can still land near plan."
            }
            if snapshot.habits.defined > 0 && snapshot.habits.loggedToday == 0 {
                return "Your habits are defined but nothing is checked off yet. One small completion keeps the streak honest."
            }
            return "Log habits, spending, and a journal entry so Guardian can connect the dots."
        }()
        return WellnessProfile(
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            dataFingerprint: snapshot.fingerprint,
            archetype: healthScore >= 70 ? "Steady on" : healthScore >= 50 ? "In motion" : "Getting started",
            healthScore: healthScore,
            factors: WellnessFactors(
                financial: WellnessFactor(score: financeScore, label: snapshot.finance.txnCount == 0 ? "Quiet money" : "Money pulse", note: "A local read from this month’s ledger."),
                mental: WellnessFactor(score: mentalScore, label: snapshot.journal.entryCount == 0 ? "No journal yet" : "Mood check", note: "Based on what you’ve written lately."),
                behavioral: WellnessFactor(score: habitScore, label: snapshot.habits.defined == 0 ? "No routines yet" : "Habit pulse", note: "From this week’s completions.")
            ),
            connections: snapshot.connections.prefix(3).map(\.signal),
            strengths: snapshot.habits.loggedToday > 0 ? ["You showed up today"] : [],
            growthAreas: snapshot.finance.budgets.contains(where: \.overBudget) ? ["A budget is stretched"] : [],
            guidance: guidance,
            nextStep: "Open the pillar that feels loudest and do one small thing.",
            localFallback: true
        )
    }

    static func isGoalPlan(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.range(of: #"\b(plan|break(?:\s*down)?|chunk|steps?)\b"#, options: .regularExpression) != nil
            && t.range(of: #"\bgoals?\b"#, options: .regularExpression) != nil
    }

    static func parseGoalTitle(_ text: String, goals: [Goal]) -> Goal? {
        let t = text.lowercased()
        return goals.first { t.contains($0.title.lowercased()) } ?? goals.first
    }

    static func isPlanMyDay(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.range(of: #"\bplan (my |the |out (my |the )?)?(day|today|tomorrow)\b"#, options: .regularExpression) != nil
            || t.range(of: #"\bschedule (my )?(day|today|tomorrow)\b"#, options: .regularExpression) != nil
            || t.contains("plan tomorrow")
    }

    static func parsePlanDate(_ text: String) -> String {
        text.lowercased().contains("tomorrow") ? addDays(dateKey(), 1) : dateKey()
    }

    static func parsePlanIntensity(_ text: String) -> String? {
        let t = text.lowercased()
        if t.range(of: #"\b(recover|easy|light|gentle|rest day)\b"#, options: .regularExpression) != nil { return "recovery" }
        if t.range(of: #"\b(ambitio|aggressive|push|hard|max)\b"#, options: .regularExpression) != nil { return "ambitious" }
        if t.range(of: #"\b(balanced|normal|regular|moderate)\b"#, options: .regularExpression) != nil { return "balanced" }
        return nil
    }

    static func parseFoodLog(_ text: String) -> (query: String, meal: MealType)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:log|add|track)\s+(?:a |an |some )?(.+?)(?:\s+(?:for|to)\s+(breakfast|lunch|dinner|snack))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let range = NSRange(t.startIndex..., in: t)
        guard let match = regex.firstMatch(in: t, range: range),
              let queryRange = Range(match.range(at: 1), in: t)
        else { return nil }
        let query = String(t[queryRange]).trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return nil }
        var meal = MealType.forHour()
        if match.numberOfRanges > 2, let mealRange = Range(match.range(at: 2), in: t) {
            meal = MealType(rawValue: String(t[mealRange]).lowercased()) ?? meal
        }
        return (query, meal)
    }

    private static func daySchedule(_ data: AppData, date: String, applied: AppliedDayPlan?, events: [CalendarEvent]) -> AgentDaySchedule {
        let items = buildMyDayItems(from: data, date: date, plan: applied, events: events)
            .filter { $0.kind != "sleep" && $0.kind != "relaxation" }
            .map { item in
            AgentDayItem(
                title: item.title,
                time: item.time,
                durationMinutes: item.durationMinutes
                    ?? data.habits.first { $0.id == item.id }?.durationMinutes
                    ?? data.activities.first { $0.id == item.id }?.durationMinutes
                    ?? applied?.blocks.first { $0.id == item.id }?.minutes
                    ?? events.first { $0.id == item.id }?.durationMinutes,
                kind: item.kind,
                location: item.location
            )
        }
        let goals = data.goals.filter { !$0.completed }.prefix(8).map { goal in
            AgentGoal(title: goal.title, progress: goal.targetValue.map { "\(Int(goal.currentValue))/\(Int($0))" })
        }
        return AgentDaySchedule(
            date: date,
            items: items,
            goals: Array(goals),
            appliedPlan: applied.map { AgentAppliedPlan(intensity: $0.intensity, restMinutes: $0.restMinutes, goalMinutes: $0.goalMinutes) }
        )
    }

    private static func categoryOptions(_ data: AppData) -> [AgentCategory] {
        CategoryEngine.options(custom: data.customCategories, includeIncome: true).map {
            AgentCategory(value: $0.id, label: $0.label)
        }
    }

    private static func priorMonthKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        let date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        return formatter.string(from: date)
    }

    private static func averageMood(_ entries: [JournalEntry]) -> Double? {
        guard !entries.isEmpty else { return nil }
        return Double(entries.reduce(0) { $0 + $1.mood }) / Double(entries.count)
    }

    private static func moodTrend(_ avg7: Double?, _ avg30: Double?) -> String {
        guard let avg7, let avg30 else { return "unknown" }
        let delta = avg7 - avg30
        if delta >= 0.4 { return "improving" }
        if delta <= -0.4 { return "declining" }
        return "stable"
    }

    private static func moodVolatility(_ moods: [Int]) -> String {
        guard moods.count >= 2 else { return "unknown" }
        let mean = Double(moods.reduce(0, +)) / Double(moods.count)
        let variance = moods.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(moods.count)
        let std = sqrt(variance)
        if std >= 1.2 { return "high" }
        if std >= 0.6 { return "moderate" }
        return "low"
    }

    private static func truncate(_ text: String, _ max: Int) -> String {
        let trimmed = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if trimmed.count <= max { return trimmed }
        return String(trimmed.prefix(max - 1)) + "…"
    }

    private static func fingerprint(_ snapshot: WellnessSnapshot) -> String {
        let payload = "\(snapshot.finance.monthSpent)|\(snapshot.finance.monthIncome)|\(snapshot.finance.txnCount)|\(snapshot.journal.entryCount)|\(snapshot.journal.avgMood7d ?? 0)|\(snapshot.habits.defined)|\(snapshot.habits.loggedToday)|\(snapshot.goals.active)|\(snapshot.health?.daysReporting ?? 0)|\(snapshot.health?.avgSteps7d ?? 0)"
        var hash: UInt32 = 5381
        for byte in payload.utf8 {
            hash = hash &* 33 &+ UInt32(byte)
        }
        return String(hash, radix: 36)
    }
}

private struct PeriodMoney {
    var id: String
    var date: String
    var name: String
    var merchantName: String?
    var amount: Double
    var category: String
    var isIncome: Bool

    var asBank: AgentBankTx {
        AgentBankTx(
            id: id,
            date: date,
            name: name,
            merchantName: merchantName,
            amount: amount,
            category: category,
            isIncome: isIncome
        )
    }

    init(from tx: MoneyTransaction, data: AppData) {
        id = tx.id
        date = String(tx.date.prefix(10))
        name = tx.description
        merchantName = nil
        amount = tx.amount
        category = CategoryEngine.resolve(
            event: MoneyEvent(
                id: tx.id,
                date: String(tx.date.prefix(10)),
                name: tx.description,
                merchant: nil,
                amount: tx.amount,
                isIncome: tx.isIncome,
                storedCategory: tx.category,
                isPlaid: false
            ),
            overrides: data.transactionOverrides,
            rules: data.categoryRules
        )
        isIncome = tx.isIncome
    }

    init(from tx: PlaidBankTransaction, data: AppData) {
        id = tx.id
        date = String(tx.date.prefix(10))
        name = tx.displayName
        merchantName = tx.merchantName
        amount = tx.dollars
        category = CategoryEngine.resolve(
            event: MoneyEvent(
                id: tx.id,
                date: String(tx.date.prefix(10)),
                name: tx.displayName,
                merchant: tx.merchantName,
                amount: tx.dollars,
                isIncome: tx.isIncome,
                storedCategory: nil,
                isPlaid: true,
                plaidCategory: tx.category
            ),
            overrides: data.transactionOverrides,
            rules: data.categoryRules
        )
        isIncome = tx.isIncome
    }
}

struct AppliedDayPlan: Codable, Equatable {
    var date: String
    var intensity: String
    var restMinutes: Int
    var goalMinutes: Int
    var blocks: [DayPlanBlock]

    init(date: String, intensity: String, restMinutes: Int, goalMinutes: Int, blocks: [DayPlanBlock] = []) {
        self.date = date
        self.intensity = intensity
        self.restMinutes = restMinutes
        self.goalMinutes = goalMinutes
        self.blocks = blocks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        intensity = try c.decode(String.self, forKey: .intensity)
        restMinutes = try c.decode(Int.self, forKey: .restMinutes)
        goalMinutes = try c.decode(Int.self, forKey: .goalMinutes)
        blocks = try c.decodeIfPresent([DayPlanBlock].self, forKey: .blocks) ?? []
    }
}
