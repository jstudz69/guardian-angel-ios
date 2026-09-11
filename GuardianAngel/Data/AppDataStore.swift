import Foundation
import Supabase

@MainActor
@Observable
final class AppDataStore {
    var data = AppData()
    var isLoading = false
    var lastError: String?

    private var userId: String?
    private var client: SupabaseClient?

    func attach(client: SupabaseClient?, userId: String?) async {
        self.client = client
        self.userId = userId
        guard client != nil, userId != nil else {
            data = AppData()
            appliedPlans = [:]
            return
        }
        loadAppliedPlans()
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

            let j = try await journals
            let t = try await txs
            let c = try await cats
            let b = try await budgets
            let h = try await habits
            let a = try await activities
            let d = try await completions
            let g = try await goals
            let f = try await foods

            data = AppData(
                journalEntries: j.map(\.model),
                transactions: t.map(\.model),
                customCategories: c.map(\.model),
                budgets: b.map(\.model),
                habits: h.map(\.model),
                activities: a.map(\.model),
                dayCompletions: d.map(\.model),
                goals: g.map(\.model),
                foodLogs: f.map(\.model)
            )
            await prunePlanActivities()
        } catch {
            lastError = error.localizedDescription
        }
        isLoading = false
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
        let tx = MoneyTransaction(
            id: newId(),
            amount: amount,
            description: description,
            category: category,
            date: date,
            isIncome: isIncome
        )
        data.transactions.insert(tx, at: 0)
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

    func addCustomCategory(label: String, id: String? = nil) async {
        guard let client, let userId else { return }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existing = data.customCategories.first(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            _ = existing
            return
        }
        if SpendCategory.allCases.contains(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame || $0.rawValue == id }) {
            return
        }
        let slug = (id?.isEmpty == false ? id! : slugify(trimmed))
        let unique = uniqueCategoryId(slug)
        let category = CustomCategory(id: unique, label: trimmed)
        data.customCategories.append(category)
        struct Write: Encodable {
            var user_id: String
            var id: String
            var label: String
        }
        try? await client.from("custom_categories").upsert(
            Write(user_id: userId, id: category.id, label: category.label)
        ).execute()
    }

    func updateTransactionCategory(id: String, category: String) async {
        guard let client, let userId else { return }
        data.transactions = data.transactions.map {
            $0.id == id ? MoneyTransaction(id: $0.id, amount: $0.amount, description: $0.description, category: category, date: $0.date, isIncome: $0.isIncome) : $0
        }
        struct Write: Encodable {
            var category: String
        }
        try? await client.from("transactions").update(Write(category: category)).eq("user_id", value: userId).eq("id", value: id).execute()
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
        }
        try? await client.from("activities").upsert(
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
                goal_id: activity.goalId
            )
        ).execute()
    }

    func deleteActivity(id: String) async {
        guard let client, let userId else { return }
        data.activities.removeAll { $0.id == id }
        let stale = data.dayCompletions.filter {
            ($0.kind == "activity" && $0.refId == id) || $0.refId.hasPrefix("\(id):")
        }
        data.dayCompletions.removeAll { completion in
            stale.contains(where: { $0.id == completion.id })
        }
        try? await client.from("activities").delete().eq("user_id", value: userId).eq("id", value: id).execute()
        for completion in stale {
            try? await client.from("day_completions").delete().eq("user_id", value: userId).eq("id", value: completion.id).execute()
        }
    }

    func removeActivities(ids: [String]) async {
        guard let client, let userId, !ids.isEmpty else { return }
        data.activities.removeAll { ids.contains($0.id) }
        for id in ids {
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
        if data.goals.contains(where: { $0.id == goal.id }) {
            data.goals = data.goals.map { $0.id == goal.id ? goal : $0 }
        } else {
            data.goals.insert(goal, at: 0)
        }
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
        }
        try? await client.from("goals").upsert(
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
                image_color: goal.imageColor
            )
        ).execute()
    }

    func deleteGoal(id: String) async {
        guard let client, let userId else { return }
        let linkedActivities = data.activities.filter { $0.goalId == id }.map(\.id)
        let linkedHabits = data.habits.filter { $0.goalId == id }.map(\.id)
        data.goals.removeAll { $0.id == id }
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
        try? await client.from("goals").delete().eq("user_id", value: userId).eq("id", value: id).execute()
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
            await addCompletion(kind: "activity", refId: activity.id, date: activity.dueDate ?? dateKey())
        } else {
            for completion in existing {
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
        data.habits.removeAll { $0.id == id }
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
        }
        try? await client.from("habits").upsert(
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
                goal_id: habit.goalId
            )
        ).execute()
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
            await removeCompletion(existing)
            return
        }
        await addCompletion(kind: item.kind, refId: item.id, date: date)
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
    enum CodingKeys: String, CodingKey {
        case id, name, type, note, time, period, location, reminder, subtasks, tags, priority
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
            goalId: goalId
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
    enum CodingKeys: String, CodingKey {
        case id, title, note, time, period, location, bucket, reminder, subtasks, tags, priority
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
            goalId: goalId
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
    enum CodingKeys: String, CodingKey {
        case id, title, completed, description, source, unit, project, reflection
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
            imageColor: imageColor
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
