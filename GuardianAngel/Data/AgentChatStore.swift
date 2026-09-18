import Foundation

@MainActor
@Observable
final class AgentChatStore {
    var messages: [ChatMessage] = [AgentChatStore.welcome]
    var isSending = false
    var isApplying = false
    var error: String?
    var analysisDays = 30
    var draft = ""

    private static let welcome = ChatMessage(
        id: "welcome",
        role: "assistant",
        text: "Hi — I can review spending, set budgets, log food, plan the day, and write to your calendar. Ask how you're doing, or say Plan my day."
    )

    func reset() {
        messages = [Self.welcome]
        error = nil
        draft = ""
    }

    func send(
        _ text: String,
        data: AppData,
        store: AppDataStore,
        calendar: CalendarStore,
        health: HealthCoachSummary?,
        plaid: PlaidStore,
        api: APIClient
    ) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        error = nil
        draft = ""
        let user = ChatMessage(id: newId(), role: "user", text: trimmed)
        messages.append(user)

        if CoachContext.isGoalPlan(trimmed) {
            let active = data.goals.filter { !$0.completed }
            if let goal = CoachContext.parseGoalTitle(trimmed, goals: active) {
                let plan = generateGoalPlan(for: goal, checkInWeekday: data.weeklyCheckInWeekday)
                store.saveGoalPlan(plan)
                messages.append(
                    ChatMessage(
                        id: newId(),
                        role: "assistant",
                        text: "I broke “\(goal.title)” into \(plan.steps.count) weekly goals. Check Habits → Goals — open this week’s target and mark it off when it’s done."
                    )
                )
            } else {
                messages.append(
                    ChatMessage(
                        id: newId(),
                        role: "assistant",
                        text: "Add a goal first, then ask me to break it into weekly goals."
                    )
                )
            }
            return
        }

        if CoachContext.isPlanMyDay(trimmed) {
            let date = CoachContext.parsePlanDate(trimmed)
            let intensity = CoachContext.parsePlanIntensity(trimmed)
            let when = date == addDays(dateKey(), 1) ? "tomorrow" : "today"
            if let intensity {
                await applyPlan(intensity: intensity, date: date, store: store, calendar: calendar, health: health)
                messages.append(
                    ChatMessage(
                        id: newId(),
                        role: "assistant",
                        text: "I built a \(intensity) plan for \(when) from your sleep, calendar, routines, and goals — including rest between blocks."
                    )
                )
            } else {
                messages.append(
                    ChatMessage(
                        id: newId(),
                        role: "assistant",
                        text: "I can lay out \(when) from your sleep, calendar, routines, and goals. Pick Recovery, Balanced, or Ambitious.",
                        planDate: date
                    )
                )
            }
            return
        }

        isSending = true
        defer { isSending = false }
        do {
            let history = messages
                .filter { $0.id != "welcome" }
                .map { AgentChatMessage(role: $0.role, content: $0.text) }
            let summary = CoachContext.appSummary(
                data: data,
                analysisDays: analysisDays,
                calendarConnected: calendar.isConnected,
                events: calendar.events,
                health: health,
                appliedPlans: store.appliedPlans,
                bankLinked: plaid.isConnected,
                plaidTransactions: plaid.transactions
            )
            let response = try await api.agentChat(messages: history, appSummary: summary)
            messages.append(
                ChatMessage(
                    id: newId(),
                    role: "assistant",
                    text: response.reply,
                    pendingActions: response.actions.isEmpty ? nil : response.actions
                )
            )
        } catch {
            if let food = CoachContext.parseFoodLog(trimmed) {
                do {
                    let hits = try await api.searchFoods(food.query).results
                    if let hit = hits.first {
                        var calories = hit.calories ?? 0
                        var protein = hit.proteinG ?? 0
                        var carbs = hit.carbsG ?? 0
                        var fat = hit.fatG ?? 0
                        var serving = hit.servingDescription ?? "1 serving"
                        var servingId = hit.servingId ?? "default"
                        if let detail = try? await api.foodDetail(hit.foodId),
                           let best = detail.servings.first(where: { $0.isDefault == true }) ?? detail.servings.first {
                            calories = best.calories
                            protein = best.proteinG
                            carbs = best.carbsG
                            fat = best.fatG
                            serving = best.description
                            servingId = best.servingId
                        }
                        let action = AgentAction.logFood(
                            name: hit.name,
                            meal: food.meal.rawValue,
                            calories: calories,
                            proteinG: protein,
                            carbsG: carbs,
                            fatG: fat,
                            quantity: 1,
                            brand: hit.brand,
                            servingDescription: serving,
                            foodId: hit.foodId,
                            servingId: servingId
                        )
                        messages.append(
                            ChatMessage(
                                id: newId(),
                                role: "assistant",
                                text: "I'll add \(hit.displayName) to \(food.meal.label) — about \(Int(calories.rounded())) kcal. Tap Apply to log it.",
                                pendingActions: [action]
                            )
                        )
                        self.error = nil
                        return
                    }
                } catch {
                    self.error = error.localizedDescription
                    return
                }
            }
            self.error = error.localizedDescription
        }
    }

    func applyActions(
        messageId: String,
        store: AppDataStore,
        calendar: CalendarStore,
        health: HealthCoachSummary?,
        api: APIClient
    ) async {
        guard let message = messages.first(where: { $0.id == messageId }),
              let actions = message.pendingActions, !actions.isEmpty, !isApplying
        else { return }
        isApplying = true
        error = nil
        defer { isApplying = false }
        var summaries: [String] = []
        var failures: [String] = []
        for action in actions {
            do {
                let line = try await execute(action, store: store, calendar: calendar, health: health, api: api)
                summaries.append(line)
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        messages = messages.map { item in
            guard item.id == messageId else { return item }
            var next = item
            next.pendingActions = nil
            next.appliedSummaries = summaries
            if !failures.isEmpty {
                next.text = "\(item.text)\n\nCould not apply: \(failures.joined(separator: "; "))"
            }
            return next
        }
        if !summaries.isEmpty {
            messages.append(
                ChatMessage(
                    id: newId(),
                    role: "assistant",
                    text: summaries.count == 1 ? "Done — \(summaries[0])." : "Done:\n" + summaries.map { "• \($0)" }.joined(separator: "\n")
                )
            )
        }
    }

    func dismissActions(messageId: String) {
        messages = messages.map { item in
            guard item.id == messageId else { return item }
            var next = item
            next.pendingActions = nil
            return next
        }
    }

    func applyPlan(intensity: String, date: String, store: AppDataStore, calendar: CalendarStore, health: HealthCoachSummary?) async {
        await store.applyDayPlan(intensity: intensity, date: date, events: calendar.events, health: health)
        messages = messages.map { item in
            guard item.planDate == date else { return item }
            var next = item
            next.planDate = nil
            return next
        }
        messages.append(
            ChatMessage(
                id: newId(),
                role: "assistant",
                text: "Applied the \(intensity) plan for \(date). Check Habits → My Day."
            )
        )
    }

    private func execute(
        _ action: AgentAction,
        store: AppDataStore,
        calendar: CalendarStore,
        health: HealthCoachSummary?,
        api: APIClient
    ) async throws -> String {
        switch action {
        case .setBudget(let category, let limit, let note):
            await store.addBudget(category: category, monthlyLimit: limit, note: note)
        case .createRoutine(let name, let habitType, let repeatRaw, let weekday, let time, let duration, let period, let note):
            await store.addHabit(
                name: name,
                type: habitType == "negative" ? .negative : .positive,
                repeat: RepeatPattern(rawValue: repeatRaw) ?? .daily,
                repeatWeekday: weekday,
                time: time,
                durationMinutes: duration,
                period: period,
                note: note
            )
        case .addTransaction(let description, let amount, let category, let isIncome):
            await store.addTransaction(
                amount: amount,
                description: description,
                category: isIncome ? SpendCategory.income.rawValue : category,
                date: dateKey(),
                isIncome: isIncome
            )
        case .createJournal(let title, let body, let mood):
            await store.saveJournal(body: body, mood: mood ?? 3, existing: nil, title: title)
        case .logHabit(let name, _, _):
            try await store.logHabitByName(name)
        case .logFood(let name, let meal, let calories, let protein, let carbs, let fat, let quantity, let brand, let serving, let foodId, let servingId):
            await store.addFood(
                FoodLog(
                    id: newId(),
                    date: dateKey(),
                    meal: MealType(rawValue: meal) ?? .snack,
                    foodId: foodId ?? newId(),
                    servingId: servingId ?? "default",
                    name: name,
                    brand: brand,
                    servingDescription: serving ?? "1 serving",
                    quantity: quantity ?? 1,
                    calories: calories,
                    proteinG: protein,
                    carbsG: carbs,
                    fatG: fat,
                    loggedAt: ISO8601DateFormatter().string(from: Date())
                )
            )
        case .createCategory(let label, let id, _):
            await store.addCustomCategory(label: label, id: id)
        case .reclassifyTransactions(let assignments):
            for row in assignments {
                await store.updateTransactionCategory(id: row.transactionId, category: row.category)
            }
        case .createCalendarEvent(let summary, let start, let end, let description, let location, let allDay, let timeZone):
            try await calendar.createEvent(
                api: api,
                summary: summary,
                start: start,
                end: end,
                description: description,
                location: location,
                allDay: allDay,
                timeZone: timeZone
            )
        case .applyDayPlan(let intensity, let date):
            await store.applyDayPlan(intensity: intensity, date: date ?? dateKey(), events: calendar.events, health: health)
        }
        return action.summary
    }
}
