import Foundation
import Supabase

@MainActor
@Observable
final class AppDataStore {
    var data = AppData()
    var stakeDays: [StakeDay] = []
    var stakeSettlements: [StakeSettlement] = []
    var isLoading = false
    var lastError: String?

    private var userId: String?
    private var client: SupabaseClient?
    private var pinnedCategories: [CustomCategory] = []
    private var storedSubgoals: [String: [Subgoal]] = [:]

    func attach(client: SupabaseClient?, userId: String?) async {
        self.client = client
        self.userId = userId
        guard client != nil, userId != nil else {
            data = AppData()
            stakeDays = []
            stakeSettlements = []
            appliedPlans = [:]
            return
        }
        loadAppliedPlans()
        loadFinanceSettings()
        await refresh()
    }

    func refresh() async {
        guard let client, let userId else { return }
        isLoading = true
        lastError = nil
        do {
            async let journals: [JournalRow] = fetch(client, "journal_entries", userId)
            async let txs: [TransactionRow] = fetch(client, "transactions", userId)
            async let cats: [CategoryRow] = fetch(client, "custom_categories", userId)
            async let budgets: [BudgetRow] = fetch(client, "budgets", userId)
            async let habits: [HabitRow] = fetch(client, "habits", userId)
            async let activities: [ActivityRow] = fetch(client, "activities", userId)
            async let completions: [CompletionRow] = fetch(client, "day_completions", userId)
            async let goals: [GoalRow] = fetch(client, "goals", userId)
            async let foods: [FoodRow] = fetch(client, "food_logs", userId)
            async let stakes: [StakeDay] = fetch(client, "stake_days", userId)
            async let settlements: [StakeSettlement] = fetch(client, "stake_settlements", userId)

            let j = try await journals
            let t = try await txs
            let c = try await cats
            let b = try await budgets
            let h = try await habits
            let a = try await activities
            let d = try await completions
            let g = try await goals
            let f = try await foods
            let stakeRows = try await stakes
            let settlementRows = try await settlements
            var categories = c.map(\.model)
            for pinned in pinnedCategories where !categories.contains(where: { $0.id == pinned.id }) {
                categories.append(pinned)
            }
            let loadedGoals = g.map { row -> Goal in
                var goal = row.model
                if let saved = storedSubgoals[goal.id] {
                    goal.subgoals = saved
                }
                return goal
            }

            data = AppData(
                journalEntries: j.map(\.model),
                transactions: t.map(\.model),
                customCategories: categories,
                budgets: b.map(\.model),
                habits: h.map(\.model),
                activities: a.map(\.model),
                dayCompletions: d.map(\.model),
                goals: loadedGoals,
                foodLogs: f.map(\.model),
                categoryRules: data.categoryRules,
                transactionOverrides: data.transactionOverrides,
                transactionSplits: data.transactionSplits,
                dismissedRecurring: data.dismissedRecurring,
                goalPlans: data.goalPlans,
                weeklyCheckInWeekday: data.weeklyCheckInWeekday
            )
            stakeDays = stakeRows
            stakeSettlements = settlementRows
            await applyCategoryRules(persistMatches: true)
            await prunePlanActivities()
        } catch {
            lastError = error.localizedDescription
        }
        isLoading = false
    }

    func refreshStakes() async {
        guard let client, let userId else { return }
        do {
            async let stakes: [StakeDay] = fetch(client, "stake_days", userId)
            async let settlements: [StakeSettlement] = fetch(client, "stake_settlements", userId)
            stakeDays = try await stakes
            stakeSettlements = try await settlements
        } catch {
            lastError = error.localizedDescription
        }
    }

    func missedStakeCents(kind: String, refId: String) -> Int {
        stakeDays
            .filter { $0.kind == kind && $0.refId == refId && $0.status == "missed" }
            .reduce(0) { $0 + $1.stakeCents }
    }

    var unpaidStakeCents: Int {
        let charged = Set(stakeSettlements.filter { $0.status == "charged" }.map(\.id))
        return stakeDays
            .filter { day in
                day.status == "missed" && (day.settlementId == nil || !charged.contains(day.settlementId ?? ""))
            }
            .reduce(0) { $0 + $1.stakeCents }
    }

    var dueStakeChargeCents: Int? {
        stakeSettlements.first { $0.status == "due" }?.chargeCents
    }

    var appliedPlans: [String: AppliedDayPlan] = [:]

    func saveJournal(body: String, mood: Int, existing: JournalEntry?, title: String? = nil) async {
        guard let client, let userId else { return }
        let now = ISO8601DateFormatter().string(from: Date())
        let resolvedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = JournalEntry(
            id: existing?.id ?? newId(),
            title: (resolvedTitle?.isEmpty == false ? resolvedTitle : nil)
                ?? (existing?.title.isEmpty == false ? existing!.title : String(body.prefix(48))),
            body: body,
            mood: mood,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
        if let existing {
            data.journalEntries = data.journalEntries.map { $0.id == existing.id ? entry : $0 }
        } else {
            data.journalEntries.insert(entry, at: 0)
        }
        struct Write: Encodable {
            var user_id: String
            var id: String
            var title: String
            var body: String
            var mood: Int
            var created_at: String
            var updated_at: String
        }
        try? await client.from("journal_entries").upsert(
            Write(
                user_id: userId,
                id: entry.id,
                title: entry.title,
                body: entry.body,
                mood: entry.mood,
                created_at: entry.createdAt,
                updated_at: entry.updatedAt
            )
        ).execute()
    }

    func addTransaction(amount: Double, description: String, category: String, date: String, isIncome: Bool) async {
        guard let client, let userId else { return }
        let manualPick = !isIncome && CategoryEngine.shouldKeepStored(category)
        let resolved = isIncome
            ? SpendCategory.income.rawValue
            : (manualPick
               ? category
               : resolvedCategory(id: nil, name: description, merchant: nil, stored: category, isPlaid: false, isIncome: false))
        let tx = MoneyTransaction(
            id: newId(),
            amount: amount,
            description: description,
            category: resolved,
            date: date,
            isIncome: isIncome
        )
        data.transactions.insert(tx, at: 0)
        if !isIncome {
            data.transactionOverrides.append(
                TransactionCategoryOverride(id: tx.id, category: resolved, manual: manualPick)
            )
            persistFinanceSettings()
        }
        struct Write: Encodable {
            var user_id: String
            var id: String
            var amount: Double
            var description: String
            var category: String
            var date: String
            var is_income: Bool
        }
        try? await client.from("transactions").upsert(
            Write(user_id: userId, id: tx.id, amount: tx.amount, description: tx.description, category: tx.category, date: tx.date, is_income: tx.isIncome)
        ).execute()
    }

    func addBudget(category: String, monthlyLimit: Double, note: String? = nil) async {
        guard let client, let userId else { return }
        if let existing = data.budgets.first(where: { $0.category == category }) {
            let next = Budget(id: existing.id, category: category, monthlyLimit: monthlyLimit, note: note ?? existing.note)
            data.budgets = data.budgets.map { $0.id == existing.id ? next : $0 }
            try? await writeBudget(next, userId: userId, client: client)
            return
        }
        let budget = Budget(id: newId(), category: category, monthlyLimit: monthlyLimit, note: note)
        data.budgets.append(budget)
        try? await writeBudget(budget, userId: userId, client: client)
    }

    @discardableResult
    func addCustomCategory(label: String, id: String? = nil) async -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if data.customCategories.contains(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            lastError = "That category already exists."
            return false
        }
        if SpendCategory.allCases.contains(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame || $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame || $0.rawValue == id }) {
            lastError = "That category already exists."
            return false
        }
        let slug = (id?.isEmpty == false ? id! : slugify(trimmed))
        let unique = uniqueCategoryId(slug)
        let category = CustomCategory(id: unique, label: trimmed)
        data.customCategories.append(category)
        if !pinnedCategories.contains(where: { $0.id == category.id }) {
            pinnedCategories.append(category)
        }
        persistFinanceSettings()
        guard let client, let userId else {
            lastError = "Sign in to save categories on your account."
            return true
        }
        struct Write: Encodable {
            var user_id: String
            var id: String
            var label: String
        }
        do {
            try await client.from("custom_categories").upsert(
                Write(user_id: userId, id: category.id, label: category.label)
            ).execute()
            lastError = nil
        } catch {
            lastError = "Saved on this device. Account sync failed."
        }
        return true
    }

    func updateTransactionCategory(id: String, category: String) async {
        await setTransactionCategory(id: id, category: category, manual: true)
    }

    func setTransactionCategory(id: String, category: String, manual: Bool) async {
        let resolved = category.isEmpty ? SpendCategory.uncategorized.rawValue : category
        let override = TransactionCategoryOverride(id: id, category: resolved, manual: manual)
        if let index = data.transactionOverrides.firstIndex(where: { $0.id == id }) {
            data.transactionOverrides[index] = override
        } else {
            data.transactionOverrides.append(override)
        }
        data.transactionSplits.removeAll { $0.id == id }
        persistFinanceSettings()
        if data.transactions.contains(where: { $0.id == id }) {
            data.transactions = data.transactions.map {
                $0.id == id
                    ? MoneyTransaction(id: $0.id, amount: $0.amount, description: $0.description, category: resolved, date: $0.date, isIncome: $0.isIncome)
                    : $0
            }
            guard let client, let userId else { return }
            struct Write: Encodable { var category: String }
            try? await client.from("transactions").update(Write(category: resolved)).eq("user_id", value: userId).eq("id", value: id).execute()
        }
    }

    func deleteCustomCategory(id: String) async {
        guard SpendCategory(rawValue: id) == nil else { return }
        guard data.customCategories.contains(where: { $0.id == id }) else { return }
        data.customCategories.removeAll { $0.id == id }
        pinnedCategories.removeAll { $0.id == id }
        data.categoryRules.removeAll { $0.category == id }
        data.transactionOverrides = data.transactionOverrides.map {
            $0.category == id
                ? TransactionCategoryOverride(id: $0.id, category: SpendCategory.uncategorized.rawValue, manual: $0.manual)
                : $0
        }
        data.transactionSplits = data.transactionSplits.map { split in
            TransactionSplit(
                id: split.id,
                allocations: split.allocations.map {
                    $0.category == id
                        ? CategoryAllocation(id: $0.id, category: SpendCategory.uncategorized.rawValue, amount: $0.amount)
                        : $0
                }
            )
        }
        let moved = data.transactions.filter { $0.category == id }
        data.transactions = data.transactions.map {
            $0.category == id
                ? MoneyTransaction(id: $0.id, amount: $0.amount, description: $0.description, category: SpendCategory.uncategorized.rawValue, date: $0.date, isIncome: $0.isIncome)
                : $0
        }
        persistFinanceSettings()
        guard let client, let userId else { return }
        try? await client.from("custom_categories").delete().eq("user_id", value: userId).eq("id", value: id).execute()
        struct Write: Encodable { var category: String }
        for tx in moved {
            try? await client.from("transactions").update(Write(category: SpendCategory.uncategorized.rawValue)).eq("user_id", value: userId).eq("id", value: tx.id).execute()
        }
    }

    func upsertCategoryRule(_ rule: CategoryRule) async {
        let trimmed = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !rule.category.isEmpty else { return }
        let next = CategoryRule(id: rule.id, pattern: trimmed, category: rule.category)
        if let index = data.categoryRules.firstIndex(where: { $0.id == next.id }) {
            data.categoryRules[index] = next
        } else {
            data.categoryRules.append(next)
        }
        persistFinanceSettings()
        await applyCategoryRules(persistMatches: true)
    }

    func setTransactionSplit(id: String, allocations: [CategoryAllocation]) async {
        let cleaned = allocations.filter { $0.amount > 0.009 && !$0.category.isEmpty }
        guard !cleaned.isEmpty else { return }
        let split = TransactionSplit(id: id, allocations: cleaned)
        if let index = data.transactionSplits.firstIndex(where: { $0.id == id }) {
            data.transactionSplits[index] = split
        } else {
            data.transactionSplits.append(split)
        }
        let primary = cleaned.max(by: { $0.amount < $1.amount })?.category ?? SpendCategory.uncategorized.rawValue
        let override = TransactionCategoryOverride(id: id, category: primary, manual: true)
        if let index = data.transactionOverrides.firstIndex(where: { $0.id == id }) {
            data.transactionOverrides[index] = override
        } else {
            data.transactionOverrides.append(override)
        }
        persistFinanceSettings()
        if data.transactions.contains(where: { $0.id == id }) {
            data.transactions = data.transactions.map {
                $0.id == id
                    ? MoneyTransaction(id: $0.id, amount: $0.amount, description: $0.description, category: primary, date: $0.date, isIncome: $0.isIncome)
                    : $0
            }
            guard let client, let userId else { return }
            struct Write: Encodable { var category: String }
            try? await client.from("transactions").update(Write(category: primary)).eq("user_id", value: userId).eq("id", value: id).execute()
        }
    }

    func dismissRecurring(id: String) {
        if !data.dismissedRecurring.contains(id) {
            data.dismissedRecurring.append(id)
            persistFinanceSettings()
        }
    }

    func setWeeklyCheckInWeekday(_ weekday: Int) {
        data.weeklyCheckInWeekday = max(0, min(6, weekday))
        persistFinanceSettings()
    }

    func saveGoalPlan(_ plan: GoalPlan) {
        if let index = data.goalPlans.firstIndex(where: { $0.id == plan.id }) {
            data.goalPlans[index] = plan
        } else {
            data.goalPlans.append(plan)
        }
        persistFinanceSettings()
    }

    func deleteGoalPlan(goalId: String) {
        data.goalPlans.removeAll { $0.id == goalId }
        persistFinanceSettings()
    }

    func recreateGoalPlan(for goal: Goal) {
        saveGoalPlan(generateGoalPlan(for: goal, checkInWeekday: data.weeklyCheckInWeekday))
    }

    func toggleGoalPlanStep(goalId: String, stepId: String) {
        guard let planIndex = data.goalPlans.firstIndex(where: { $0.id == goalId }) else { return }
        data.goalPlans[planIndex].steps = data.goalPlans[planIndex].steps.map { step in
            guard step.id == stepId else { return step }
            var next = step
            next.done.toggle()
            return next
        }
        persistFinanceSettings()
    }

    func deleteCategoryRule(id: String) async {
        data.categoryRules.removeAll { $0.id == id }
        persistFinanceSettings()
        await applyCategoryRules(persistMatches: true)
    }

    func applyCategoryRules(persistMatches: Bool) async {
        var changed: [MoneyTransaction] = []
        data.transactions = data.transactions.map { tx in
            if tx.isIncome { return tx }
            if data.transactionOverrides.contains(where: { $0.id == tx.id && $0.manual }) { return tx }
            if let rule = CategoryEngine.matchingRule(name: tx.description, merchant: nil, rules: data.categoryRules) {
                guard tx.category != rule.category else { return tx }
                let next = MoneyTransaction(
                    id: tx.id,
                    amount: tx.amount,
                    description: tx.description,
                    category: rule.category,
                    date: tx.date,
                    isIncome: tx.isIncome
                )
                changed.append(next)
                return next
            }
            if data.transactionOverrides.contains(where: { $0.id == tx.id && !$0.manual }),
               tx.category != SpendCategory.uncategorized.rawValue {
                let next = MoneyTransaction(
                    id: tx.id,
                    amount: tx.amount,
                    description: tx.description,
                    category: SpendCategory.uncategorized.rawValue,
                    date: tx.date,
                    isIncome: tx.isIncome
                )
                changed.append(next)
                return next
            }
            return tx
        }
        for tx in data.transactions where !tx.isIncome {
            if data.transactionOverrides.contains(where: { $0.id == tx.id && $0.manual }) { continue }
            if let rule = CategoryEngine.matchingRule(name: tx.description, merchant: nil, rules: data.categoryRules) {
                let override = TransactionCategoryOverride(id: tx.id, category: rule.category, manual: false)
                if let index = data.transactionOverrides.firstIndex(where: { $0.id == tx.id }) {
                    if !data.transactionOverrides[index].manual {
                        data.transactionOverrides[index] = override
                    }
                } else {
                    data.transactionOverrides.append(override)
                }
            } else {
                data.transactionOverrides.removeAll { $0.id == tx.id && !$0.manual }
            }
        }
        persistFinanceSettings()
        guard persistMatches, let client, let userId else { return }
        struct Write: Encodable { var category: String }
        for tx in changed {
            try? await client.from("transactions").update(Write(category: tx.category)).eq("user_id", value: userId).eq("id", value: tx.id).execute()
        }
    }

    func resolvedCategory(id: String?, name: String, merchant: String?, stored: String?, isPlaid: Bool, isIncome: Bool) -> String {
        CategoryEngine.resolve(
            event: MoneyEvent(
                id: id ?? "",
                date: "",
                name: name,
                merchant: merchant,
                amount: 0,
                isIncome: isIncome,
                storedCategory: stored,
                isPlaid: isPlaid
            ),
            overrides: data.transactionOverrides,
            rules: data.categoryRules
        )
    }

    func addActivity(
        title: String,
        dueDate: String? = nil,
        time: String? = nil,
        durationMinutes: Int? = nil,
        repeat pattern: RepeatPattern = .none,
        note: String? = nil,
        location: String? = nil
    ) async {
        let activity = ActivityItem(
            id: newId(),
            title: title,
            note: note,
            dueDate: dueDate ?? dateKey(),
            repeat: pattern,
            repeatWeekday: nil,
            repeatWeekdays: [],
            time: time,
            durationMinutes: durationMinutes,
            period: periodFromTime(time),
            location: cleanedLocation(location),
            bucket: "scheduled",
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
        await upsertActivity(activity)
    }

    func upsertActivity(_ activity: ActivityItem) async {
        guard let client, let userId else { return }
        var activity = activity
        let previous = data.activities.first { $0.id == activity.id }
        activity.stake = StakeCommitment.preserved(incoming: activity.stake, existing: previous?.stake)
        if data.activities.contains(where: { $0.id == activity.id }) {
            data.activities = data.activities.map { $0.id == activity.id ? activity : $0 }
        } else {
            data.activities.insert(activity, at: 0)
        }
        struct Write: Encodable {
            var user_id: String
            var id: String
            var title: String
            var note: String?
            var due_date: String?
            var `repeat`: String
            var repeat_weekday: Int?
            var repeat_weekdays: [Int]
            var time: String?
            var duration_minutes: Int?
            var period: String?
            var location: String?
            var bucket: String
            var created_at: String
            var times_per_day: Int?
            var reminder: String?
            var subtasks: [Subtask]
            var tags: [String]
            var priority: String
            var goal_id: String?
            var stake: StakeCommitment?
            var verification: ItemVerification?
        }
        do {
            try await client.from("activities").upsert(
            Write(
                user_id: userId,
                id: activity.id,
                title: activity.title,
                note: activity.note,
                due_date: activity.dueDate,
                repeat: activity.repeat.rawValue,
                repeat_weekday: activity.repeatWeekday,
                repeat_weekdays: activity.repeatWeekdays,
                time: activity.time,
                duration_minutes: activity.durationMinutes,
                period: activity.period,
                location: activity.location,
                bucket: activity.bucket,
                created_at: activity.createdAt,
                times_per_day: activity.timesPerDay,
                reminder: activity.reminder,
                subtasks: activity.subtasks,
                tags: activity.tags,
                priority: activity.priority.rawValue,
                goal_id: activity.goalId,
                stake: activity.stake,
                verification: activity.verification
            )
            ).execute()
            await refreshStakes()
        } catch {
            lastError = error.localizedDescription
            await refresh()
        }
    }

    func deleteActivity(id: String) async {
        guard let client, let userId else { return }
        if data.activities.first(where: { $0.id == id })?.stake?.isLocked() == true {
            lastError = "This activity is locked while its stake is active."
            return
        }
        let snapshot = data
        data.activities.removeAll { $0.id == id }
        AppUsageStore.shared.unbind(habitId: id)
        let stale = data.dayCompletions.filter {
            ($0.kind == "activity" && $0.refId == id) || $0.refId.hasPrefix("\(id):")
        }
        data.dayCompletions.removeAll { completion in
            stale.contains(where: { $0.id == completion.id })
        }
        do {
            try await client.from("activities").delete().eq("user_id", value: userId).eq("id", value: id).execute()
            for completion in stale {
                try await client.from("day_completions").delete().eq("user_id", value: userId).eq("id", value: completion.id).execute()
            }
        } catch {
            data = snapshot
            lastError = error.localizedDescription
        }
    }

    func removeActivities(ids: [String]) async {
        guard let client, let userId, !ids.isEmpty else { return }
        let removable = ids.filter { id in
            data.activities.first { $0.id == id }?.stake?.isLocked() != true
        }
        guard !removable.isEmpty else { return }
        data.activities.removeAll { removable.contains($0.id) }
        for id in removable {
            try? await client.from("activities").delete().eq("user_id", value: userId).eq("id", value: id).execute()
        }
    }

    func addGoal(title: String) async {
        await upsertGoal(
            Goal(
                id: newId(),
                title: title,
                currentValue: 0,
                targetValue: nil,
                completed: false,
                source: "behavior",
                startDate: dateKey(),
                startingValue: 0,
                createdAt: ISO8601DateFormatter().string(from: Date())
            )
        )
    }

    func upsertGoal(_ goal: Goal) async {
        guard let client, let userId else { return }
        var goal = goal
        let previous = data.goals.first { $0.id == goal.id }
        goal.stake = StakeCommitment.preserved(incoming: goal.stake, existing: previous?.stake)
        if data.goals.contains(where: { $0.id == goal.id }) {
            data.goals = data.goals.map { $0.id == goal.id ? goal : $0 }
        } else {
            data.goals.insert(goal, at: 0)
        }
        storedSubgoals[goal.id] = goal.subgoals
        persistFinanceSettings()
        struct Write: Encodable {
            var user_id: String
            var id: String
            var title: String
            var description: String?
            var source: String
            var target_value: Double?
            var current_value: Double
            var unit: String?
            var due_date: String?
            var start_date: String?
            var starting_value: Double?
            var project: String?
            var reflection: GoalReflection?
            var completed: Bool
            var created_at: String
            var image_color: String?
            var stake: StakeCommitment?
        }
        do {
            try await client.from("goals").upsert(
            Write(
                user_id: userId,
                id: goal.id,
                title: goal.title,
                description: goal.description,
                source: goal.source.isEmpty ? "behavior" : goal.source,
                target_value: goal.targetValue,
                current_value: goal.currentValue,
                unit: goal.unit,
                due_date: goal.dueDate,
                start_date: goal.startDate,
                starting_value: goal.startingValue,
                project: goal.project,
                reflection: goal.reflection,
                completed: goal.completed,
                created_at: goal.createdAt.isEmpty ? ISO8601DateFormatter().string(from: Date()) : goal.createdAt,
                image_color: goal.imageColor,
                stake: goal.stake
            )
            ).execute()
            await refreshStakes()
        } catch {
            lastError = error.localizedDescription
            await refresh()
        }
    }

    func deleteGoal(id: String) async {
        guard let client, let userId else { return }
        if data.goals.first(where: { $0.id == id })?.stake?.isLocked() == true {
            lastError = "This goal is locked while its stake is active."
            return
        }
        let snapshot = data
        let savedSubgoals = storedSubgoals[id]
        let linkedActivities = data.activities.filter { $0.goalId == id }.map(\.id)
        let linkedHabits = data.habits.filter { $0.goalId == id }.map(\.id)
        data.goals.removeAll { $0.id == id }
        data.goalPlans.removeAll { $0.id == id }
        storedSubgoals.removeValue(forKey: id)
        persistFinanceSettings()
        data.activities = data.activities.map { activity in
            guard activity.goalId == id else { return activity }
            var next = activity
            next.goalId = nil
            return next
        }
        data.habits = data.habits.map { habit in
            guard habit.goalId == id else { return habit }
            var next = habit
            next.goalId = nil
            return next
        }
        do {
            try await client.from("goals").delete().eq("user_id", value: userId).eq("id", value: id).execute()
        } catch {
            data = snapshot
            if let savedSubgoals { storedSubgoals[id] = savedSubgoals }
            persistFinanceSettings()
            lastError = error.localizedDescription
            return
        }
        for activityId in linkedActivities {
            if let activity = data.activities.first(where: { $0.id == activityId }) {
                await upsertActivity(activity)
            }
        }
        for habitId in linkedHabits {
            if let habit = data.habits.first(where: { $0.id == habitId }) {
                await upsertHabit(habit)
            }
        }
    }

    func toggleActivityComplete(_ activity: ActivityItem) async {
        let existing = data.dayCompletions.filter { $0.kind == "activity" && $0.refId == activity.id }
        if existing.isEmpty {
            let day = activity.dueDate ?? dateKey()
            AppUsageStore.shared.noteManualCheck(habitId: activity.id, date: day)
            await addCompletion(kind: "activity", refId: activity.id, date: day)
        } else {
            for completion in existing {
                let place = StakeWatch.shared.note(kind: "activity", id: activity.id, on: completion.date, verify: true)?.placeHit == true
                AppUsageStore.shared.noteManualClear(habitId: activity.id, date: completion.date, placeHit: place)
                await removeCompletion(completion)
            }
        }
    }

    func addHabit(
        name: String,
        type: HabitKind = .positive,
        repeat pattern: RepeatPattern = .daily,
        repeatWeekday: Int? = nil,
        time: String? = nil,
        durationMinutes: Int? = nil,
        period: String? = nil,
        note: String? = nil,
        location: String? = nil
    ) async {
        let habit = Habit(
            id: newId(),
            name: name,
            type: type,
            note: note,
            repeat: pattern,
            repeatWeekday: repeatWeekday,
            repeatWeekdays: [],
            time: time,
            durationMinutes: durationMinutes,
            period: period ?? periodFromTime(time),
            location: cleanedLocation(location),
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
        await upsertHabit(habit)
    }

    func deleteHabit(id: String) async {
        guard let client, let userId else { return }
        if data.habits.first(where: { $0.id == id })?.stake?.isLocked() == true {
            lastError = "This habit is locked while its stake is active."
            return
        }
        data.habits.removeAll { $0.id == id }
        AppUsageStore.shared.unbind(habitId: id)
        let stale = data.dayCompletions.filter {
            ($0.kind == "routine" && $0.refId == id) || $0.refId.hasPrefix("\(id):")
        }
        data.dayCompletions.removeAll { completion in
            stale.contains(where: { $0.id == completion.id })
        }
        try? await client.from("habits").delete().eq("user_id", value: userId).eq("id", value: id).execute()
        for completion in stale {
            try? await client.from("day_completions").delete().eq("user_id", value: userId).eq("id", value: completion.id).execute()
        }
    }

    func upsertHabit(_ habit: Habit) async {
        guard let client, let userId else { return }
        var habit = habit
        let previous = data.habits.first { $0.id == habit.id }
        habit.stake = StakeCommitment.preserved(incoming: habit.stake, existing: previous?.stake)
        if data.habits.contains(where: { $0.id == habit.id }) {
            data.habits = data.habits.map { $0.id == habit.id ? habit : $0 }
        } else {
            data.habits.insert(habit, at: 0)
        }
        struct Write: Encodable {
            var user_id: String
            var id: String
            var name: String
            var type: String
            var note: String?
            var `repeat`: String
            var repeat_weekday: Int?
            var repeat_weekdays: [Int]
            var time: String?
            var duration_minutes: Int?
            var period: String?
            var location: String?
            var created_at: String?
            var target_minutes_per_day: Int?
            var times_per_day: Int?
            var reminder: String?
            var subtasks: [Subtask]
            var tags: [String]
            var priority: String
            var goal_id: String?
            var stake: StakeCommitment?
            var verification: ItemVerification?
        }
        do {
            try await client.from("habits").upsert(
                Write(
                    user_id: userId,
                    id: habit.id,
                    name: habit.name,
                    type: habit.type.rawValue,
                    note: habit.note,
                    repeat: habit.repeat.rawValue,
                    repeat_weekday: habit.repeatWeekday,
                    repeat_weekdays: habit.repeatWeekdays,
                    time: habit.time,
                    duration_minutes: habit.durationMinutes,
                    period: habit.period,
                    location: habit.location,
                    created_at: habit.createdAt,
                    target_minutes_per_day: habit.targetMinutesPerDay,
                    times_per_day: habit.timesPerDay,
                    reminder: habit.reminder,
                    subtasks: habit.subtasks,
                    tags: habit.tags,
                    priority: habit.priority.rawValue,
                    goal_id: habit.goalId,
                    stake: habit.stake,
                    verification: habit.verification
                )
            ).execute()
            await refreshStakes()
        } catch {
            lastError = error.localizedDescription
            await refresh()
        }
    }

    func logHabitByName(_ name: String, date: String = dateKey()) async throws {
        let query = name.lowercased()
        guard let habit = data.habits.first(where: { $0.name.lowercased() == query })
            ?? data.habits.first(where: { $0.name.lowercased().contains(query) })
        else {
            throw APIClientError.badStatus(404, "No routine found matching \"\(name)\"")
        }
        let item = DayItem(
            id: habit.id,
            kind: "routine",
            title: habit.name,
            time: habit.time,
            location: habit.location,
            completed: data.dayCompletions.contains { $0.kind == "routine" && $0.refId == habit.id && $0.date == date }
        )
        if !item.completed {
            await toggleDayItem(item, date: date)
        }
    }

    func applyDayPlan(intensity: String, date: String, events: [CalendarEvent], health: HealthCoachSummary?) async {
        await prunePlanActivities()
        let built = await DayPlanEngine.build(intensity: intensity, date: date, data: data, events: events, health: health)
        appliedPlans[date] = built
        persistAppliedPlans()
    }

    func clearDayPlan(date: String) {
        appliedPlans.removeValue(forKey: date)
        persistAppliedPlans()
    }

    func recreateDayPlan(date: String, events: [CalendarEvent], health: HealthCoachSummary?) async {
        let intensity = appliedPlans[date]?.intensity ?? "balanced"
        await applyDayPlan(intensity: intensity, date: date, events: events, health: health)
    }

    private func prunePlanActivities() async {
        let stale = data.activities.filter { DayPlanEngine.isPlanGenerated($0) }
        await removeActivities(ids: stale.map(\.id))
    }

    func toggleDayItem(_ item: DayItem, date: String) async {
        guard item.completable else { return }
        guard client != nil, userId != nil else { return }
        if item.kind == "focus" {
            await toggleFocusSprint(item, date: date)
            return
        }
        if let existing = data.dayCompletions.first(where: { $0.kind == item.kind && $0.refId == item.id && $0.date == date }) {
            if item.kind == "routine" || item.kind == "activity" {
                let place = StakeWatch.shared.note(kind: item.kind, id: item.id, on: date, verify: true)?.placeHit == true
                AppUsageStore.shared.noteManualClear(habitId: item.id, date: date, placeHit: place)
            }
            await removeCompletion(existing)
            return
        }
        if item.kind == "routine" || item.kind == "activity" {
            AppUsageStore.shared.noteManualCheck(habitId: item.id, date: date)
        }
        await addCompletion(kind: item.kind, refId: item.id, date: date)
    }

    func completeFromProof(kind: String, id: String, date: String) async {
        guard client != nil, userId != nil else { return }
        guard kind == "routine" || kind == "activity" else { return }
        let done = data.dayCompletions.contains { $0.kind == kind && $0.refId == id && $0.date == date }
        guard !done else { return }
        await addCompletion(kind: kind, refId: id, date: date)
    }

    func completeProofs(_ hits: [VerificationHit]) async {
        for hit in hits {
            guard !AppUsageLedger.isCleared(habitId: hit.id, day: hit.day) else { continue }
            await completeFromProof(kind: hit.kind, id: hit.id, date: hit.day)
        }
    }

    private func toggleFocusSprint(_ item: DayItem, date: String) async {
        guard let parentId = item.parentId, let parentKind = item.parentKind, let total = item.sprintTotal, total > 0 else {
            if let existing = data.dayCompletions.first(where: { $0.kind == item.kind && $0.refId == item.id && $0.date == date }) {
                await removeCompletion(existing)
            } else {
                await addCompletion(kind: item.kind, refId: item.id, date: date)
            }
            return
        }
        if let existing = data.dayCompletions.first(where: { $0.kind == "focus" && $0.refId == item.id && $0.date == date }) {
            await removeCompletion(existing)
            await syncFocusParent(item, date: date)
            return
        }
        if let parent = data.dayCompletions.first(where: { $0.kind == parentKind && $0.refId == parentId && $0.date == date }) {
            await removeCompletion(parent)
            for index in 1 ... total {
                let sprintId = "\(parentId):focus:\(index)"
                guard sprintId != item.id else { continue }
                if !data.dayCompletions.contains(where: { $0.kind == "focus" && $0.refId == sprintId && $0.date == date }) {
                    await addCompletion(kind: "focus", refId: sprintId, date: date)
                }
            }
            return
        }
        await addCompletion(kind: "focus", refId: item.id, date: date)
        await syncFocusParent(item, date: date)
    }

    private func syncFocusParent(_ item: DayItem, date: String) async {
        guard item.kind == "focus",
              let parentId = item.parentId,
              let parentKind = item.parentKind,
              let total = item.sprintTotal,
              total > 0
        else { return }
        let prefix = "\(parentId):focus:"
        let done = data.dayCompletions.filter { $0.kind == "focus" && $0.date == date && $0.refId.hasPrefix(prefix) }.count
        if let existing = data.dayCompletions.first(where: { $0.kind == parentKind && $0.refId == parentId && $0.date == date }) {
            if done < total {
                await removeCompletion(existing)
            }
            return
        }
        guard done >= total else { return }
        await addCompletion(kind: parentKind, refId: parentId, date: date)
    }

    private func addCompletion(kind: String, refId: String, date: String) async {
        guard let client, let userId else { return }
        let completion = DayCompletion(id: newId(), kind: kind, refId: refId, date: date)
        data.dayCompletions.append(completion)
        struct Write: Encodable {
            var user_id: String
            var id: String
            var kind: String
            var ref_id: String
            var date: String
        }
        try? await client.from("day_completions").upsert(
            Write(user_id: userId, id: completion.id, kind: completion.kind, ref_id: completion.refId, date: completion.date)
        ).execute()
    }

    private func removeCompletion(_ existing: DayCompletion) async {
        guard let client, let userId else { return }
        data.dayCompletions.removeAll { $0.id == existing.id }
        try? await client.from("day_completions").delete().eq("user_id", value: userId).eq("id", value: existing.id).execute()
    }

    func addFood(_ log: FoodLog) async {
        guard let client, let userId else { return }
        data.foodLogs.insert(log, at: 0)
        struct Write: Encodable {
            var user_id: String
            var id: String
            var date: String
            var meal: String
            var food_id: String
            var serving_id: String
            var name: String
            var brand: String?
            var serving_description: String
            var quantity: Double
            var calories: Double
            var protein_g: Double
            var carbs_g: Double
            var fat_g: Double
            var logged_at: String
        }
        try? await client.from("food_logs").upsert(
            Write(
                user_id: userId,
                id: log.id,
                date: log.date,
                meal: log.meal.rawValue,
                food_id: log.foodId,
                serving_id: log.servingId,
                name: log.name,
                brand: log.brand,
                serving_description: log.servingDescription,
                quantity: log.quantity,
                calories: log.calories,
                protein_g: log.proteinG,
                carbs_g: log.carbsG,
                fat_g: log.fatG,
                logged_at: log.loggedAt
            )
        ).execute()
    }

    func removeFood(id: String) async {
        guard let client, let userId else { return }
        data.foodLogs.removeAll { $0.id == id }
        try? await client.from("food_logs").delete().eq("user_id", value: userId).eq("id", value: id).execute()
    }

    private func fetch<T: Decodable>(_ client: SupabaseClient, _ table: String, _ userId: String) async throws -> [T] {
        try await client.from(table).select().eq("user_id", value: userId).execute().value
    }

    private func writeBudget(_ budget: Budget, userId: String, client: SupabaseClient) async throws {
        struct Write: Encodable {
            var user_id: String
            var id: String
            var category: String
            var monthly_limit: Double
            var note: String?
        }
        try await client.from("budgets").upsert(
            Write(user_id: userId, id: budget.id, category: budget.category, monthly_limit: budget.monthlyLimit, note: budget.note)
        ).execute()
    }

    private func slugify(_ label: String) -> String {
        let slug = label.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return slug.isEmpty ? "category" : slug
    }

    private func uniqueCategoryId(_ desired: String) -> String {
        var id = desired
        var n = 2
        let taken = Set(SpendCategory.allCases.map(\.rawValue) + data.customCategories.map(\.id))
        while taken.contains(id) {
            id = "\(desired)_\(n)"
            n += 1
        }
        return id
    }

    private func persistFinanceSettings() {
        guard let userId else { return }
        struct Payload: Codable {
            var rules: [CategoryRule]
            var overrides: [TransactionCategoryOverride]
            var splits: [TransactionSplit]
            var dismissedRecurring: [String]
            var weeklyCheckInWeekday: Int
            var goalPlans: [GoalPlan]
            var customCategories: [CustomCategory]
            var subgoals: [String: [Subgoal]]
        }
        let payload = Payload(
            rules: data.categoryRules,
            overrides: data.transactionOverrides,
            splits: data.transactionSplits,
            dismissedRecurring: data.dismissedRecurring,
            weeklyCheckInWeekday: data.weeklyCheckInWeekday,
            goalPlans: data.goalPlans,
            customCategories: pinnedCategories,
            subgoals: storedSubgoals
        )
        guard let encoded = try? JSONEncoder().encode(payload) else { return }
        UserDefaults.standard.set(encoded, forKey: "ga.finance.\(userId)")
    }

    private func loadFinanceSettings() {
        guard let userId, let raw = UserDefaults.standard.data(forKey: "ga.finance.\(userId)") else {
            data.categoryRules = []
            data.transactionOverrides = []
            data.transactionSplits = []
            data.dismissedRecurring = []
            data.goalPlans = []
            data.weeklyCheckInWeekday = 0
            return
        }
        struct Payload: Codable {
            var rules: [CategoryRule]
            var overrides: [TransactionCategoryOverride]
            var splits: [TransactionSplit]?
            var dismissedRecurring: [String]?
            var weeklyCheckInWeekday: Int?
            var goalPlans: [GoalPlan]?
            var customCategories: [CustomCategory]?
            var subgoals: [String: [Subgoal]]?
        }
        let payload = try? JSONDecoder().decode(Payload.self, from: raw)
        data.categoryRules = payload?.rules ?? []
        data.transactionOverrides = payload?.overrides ?? []
        data.transactionSplits = payload?.splits ?? []
        data.dismissedRecurring = payload?.dismissedRecurring ?? []
        data.weeklyCheckInWeekday = payload?.weeklyCheckInWeekday ?? 0
        data.goalPlans = payload?.goalPlans ?? []
        pinnedCategories = payload?.customCategories ?? []
        storedSubgoals = payload?.subgoals ?? [:]
        for pinned in pinnedCategories where !data.customCategories.contains(where: { $0.id == pinned.id }) {
            data.customCategories.append(pinned)
        }
        if !storedSubgoals.isEmpty {
            data.goals = data.goals.map { goal in
                var next = goal
                if let saved = storedSubgoals[goal.id] {
                    next.subgoals = saved
                }
                return next
            }
        }
    }

    private func persistAppliedPlans() {
        guard let userId, let data = try? JSONEncoder().encode(appliedPlans) else { return }
        UserDefaults.standard.set(data, forKey: "ga.dayplans.\(userId)")
    }

    private func loadAppliedPlans() {
        guard let userId, let raw = UserDefaults.standard.data(forKey: "ga.dayplans.\(userId)") else {
            appliedPlans = [:]
            return
        }
        appliedPlans = (try? JSONDecoder().decode([String: AppliedDayPlan].self, from: raw)) ?? [:]
    }
}

private func periodFromTime(_ time: String?) -> String? {
    guard let time, time.count >= 2, let hour = Int(time.prefix(2)) else { return nil }
    if hour < 12 { return "morning" }
    if hour < 17 { return "afternoon" }
    return "evening"
}

private func cleanedLocation(_ location: String?) -> String? {
    let trimmed = location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
}

private struct FlexID: Decodable {
    var value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s; return }
        if let u = try? c.decode(UUID.self) { value = u.uuidString.lowercased(); return }
        value = String(try c.decode(Int.self))
    }
}

private struct FlexDouble: Decodable {
    var value: Double
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = 0; return }
        if let d = try? c.decode(Double.self) { value = d; return }
        if let i = try? c.decode(Int.self) { value = Double(i); return }
        if let s = try? c.decode(String.self), let d = Double(s) { value = d; return }
        value = 0
    }
}

private struct JournalRow: Decodable {
    var id: FlexID
    var title: String?
    var body: String?
    var mood: Int?
    var createdAt: String
    var updatedAt: String?
    enum CodingKeys: String, CodingKey {
        case id, title, body, mood
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    var model: JournalEntry {
        JournalEntry(id: id.value, title: title ?? "", body: body ?? "", mood: mood ?? 3, createdAt: createdAt, updatedAt: updatedAt ?? createdAt)
    }
}

private struct TransactionRow: Decodable {
    var id: FlexID
    var amount: FlexDouble
    var description: String?
    var category: String
    var date: String
    var isIncome: Bool?
    enum CodingKeys: String, CodingKey {
        case id, amount, description, category, date
        case isIncome = "is_income"
    }
    var model: MoneyTransaction {
        MoneyTransaction(id: id.value, amount: amount.value, description: description ?? "", category: category, date: String(date.prefix(10)), isIncome: isIncome ?? false)
    }
}

private struct CategoryRow: Decodable {
    var id: FlexID
    var label: String
    var model: CustomCategory { CustomCategory(id: id.value, label: label) }
}

private struct BudgetRow: Decodable {
    var id: FlexID
    var category: String
    var monthlyLimit: FlexDouble
    var note: String?
    enum CodingKeys: String, CodingKey {
        case id, category, note
        case monthlyLimit = "monthly_limit"
    }
    var model: Budget { Budget(id: id.value, category: category, monthlyLimit: monthlyLimit.value, note: note) }
}

private struct HabitRow: Decodable {
    var id: FlexID
    var name: String
    var type: String?
    var note: String?
    var `repeat`: String?
    var repeatWeekday: Int?
    var repeatWeekdays: [Int]?
    var time: String?
    var durationMinutes: Int?
    var period: String?
    var location: String?
    var createdAt: String?
    var targetMinutesPerDay: Int?
    var timesPerDay: Int?
    var reminder: String?
    var subtasks: [Subtask]?
    var tags: [String]?
    var priority: String?
    var goalId: String?
    var stake: StakeCommitment?
    var verification: ItemVerification?
    enum CodingKeys: String, CodingKey {
        case id, name, type, note, time, period, location, reminder, subtasks, tags, priority, stake, verification
        case `repeat`
        case repeatWeekday = "repeat_weekday"
        case repeatWeekdays = "repeat_weekdays"
        case durationMinutes = "duration_minutes"
        case createdAt = "created_at"
        case targetMinutesPerDay = "target_minutes_per_day"
        case timesPerDay = "times_per_day"
        case goalId = "goal_id"
    }
    var model: Habit {
        Habit(
            id: id.value,
            name: name,
            type: type == "negative" ? .negative : .positive,
            note: note,
            `repeat`: RepeatPattern(rawValue: `repeat` ?? "daily") ?? .daily,
            repeatWeekday: repeatWeekday,
            repeatWeekdays: repeatWeekdays ?? [],
            time: time,
            durationMinutes: durationMinutes,
            period: period,
            location: location,
            createdAt: createdAt,
            targetMinutesPerDay: targetMinutesPerDay,
            timesPerDay: timesPerDay,
            reminder: reminder,
            subtasks: subtasks ?? [],
            tags: tags ?? [],
            priority: TaskPriority(rawValue: priority ?? "medium") ?? .medium,
            goalId: goalId,
            stake: stake,
            verification: verification
        )
    }
}

private struct ActivityRow: Decodable {
    var id: FlexID
    var title: String
    var note: String?
    var dueDate: String?
    var `repeat`: String?
    var repeatWeekday: Int?
    var repeatWeekdays: [Int]?
    var time: String?
    var durationMinutes: Int?
    var period: String?
    var location: String?
    var bucket: String?
    var createdAt: String
    var timesPerDay: Int?
    var reminder: String?
    var subtasks: [Subtask]?
    var tags: [String]?
        var priority: String?
        var goalId: String?
        var stake: StakeCommitment?
        var verification: ItemVerification?
    enum CodingKeys: String, CodingKey {
        case id, title, note, time, period, location, bucket, reminder, subtasks, tags, priority, stake, verification
        case dueDate = "due_date"
        case `repeat`
        case repeatWeekday = "repeat_weekday"
        case repeatWeekdays = "repeat_weekdays"
        case durationMinutes = "duration_minutes"
        case createdAt = "created_at"
        case timesPerDay = "times_per_day"
        case goalId = "goal_id"
    }
    var model: ActivityItem {
        ActivityItem(
            id: id.value,
            title: title,
            note: note,
            dueDate: dueDate.map { String($0.prefix(10)) },
            `repeat`: RepeatPattern(rawValue: `repeat` ?? "none") ?? .none,
            repeatWeekday: repeatWeekday,
            repeatWeekdays: repeatWeekdays ?? [],
            time: time,
            durationMinutes: durationMinutes,
            period: period,
            location: location,
            bucket: bucket ?? "scheduled",
            createdAt: createdAt,
            timesPerDay: timesPerDay,
            reminder: reminder,
            subtasks: subtasks ?? [],
            tags: tags ?? [],
            priority: TaskPriority(rawValue: priority ?? "medium") ?? .medium,
            goalId: goalId,
            stake: stake,
            verification: verification
        )
    }
}

private struct CompletionRow: Decodable {
    var id: FlexID
    var kind: String
    var refId: FlexID
    var date: String
    enum CodingKeys: String, CodingKey {
        case id, kind, date
        case refId = "ref_id"
    }
    var model: DayCompletion {
        DayCompletion(id: id.value, kind: kind, refId: refId.value, date: String(date.prefix(10)))
    }
}

private struct GoalRow: Decodable {
    var id: FlexID
    var title: String
    var currentValue: FlexDouble?
    var targetValue: FlexDouble?
    var completed: Bool?
    var description: String?
    var source: String?
    var unit: String?
    var dueDate: String?
    var startDate: String?
    var startingValue: FlexDouble?
    var project: String?
    var reflection: GoalReflection?
    var createdAt: String?
        var imageColor: String?
        var stake: StakeCommitment?
    enum CodingKeys: String, CodingKey {
        case id, title, completed, description, source, unit, project, reflection, stake
        case currentValue = "current_value"
        case targetValue = "target_value"
        case dueDate = "due_date"
        case startDate = "start_date"
        case startingValue = "starting_value"
        case createdAt = "created_at"
        case imageColor = "image_color"
    }
    var model: Goal {
        Goal(
            id: id.value,
            title: title,
            currentValue: currentValue?.value ?? 0,
            targetValue: targetValue?.value,
            completed: completed ?? false,
            description: description,
            source: source ?? "behavior",
            unit: unit,
            dueDate: dueDate.map { String($0.prefix(10)) },
            startDate: startDate.map { String($0.prefix(10)) },
            startingValue: startingValue?.value,
            project: project,
            reflection: reflection,
            createdAt: createdAt ?? "",
            imageColor: imageColor,
            stake: stake
        )
    }
}

private struct FoodRow: Decodable {
    var id: FlexID
    var date: String
    var meal: String
    var foodId: String
    var servingId: String
    var name: String
    var brand: String?
    var servingDescription: String
    var quantity: FlexDouble
    var calories: FlexDouble
    var proteinG: FlexDouble
    var carbsG: FlexDouble
    var fatG: FlexDouble
    var loggedAt: String
    enum CodingKeys: String, CodingKey {
        case id, date, meal, name, brand, quantity, calories
        case foodId = "food_id"
        case servingId = "serving_id"
        case servingDescription = "serving_description"
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case loggedAt = "logged_at"
    }
    var model: FoodLog {
        FoodLog(
            id: id.value,
            date: String(date.prefix(10)),
            meal: MealType(rawValue: meal) ?? .snack,
            foodId: foodId,
            servingId: servingId,
            name: name,
            brand: brand,
            servingDescription: servingDescription,
            quantity: quantity.value,
            calories: calories.value,
            proteinG: proteinG.value,
            carbsG: carbsG.value,
            fatG: fatG.value,
            loggedAt: loggedAt
        )
    }
}
