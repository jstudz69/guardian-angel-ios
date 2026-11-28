import SwiftUI

struct HabitsView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(SessionStore.self) private var session
    @Environment(HealthMetricsStore.self) private var health
    @Environment(HabitNotificationStore.self) private var notifications
    @Environment(AppUsageStore.self) private var usage
    @State private var sub: Sub = .myDay
    @State private var selectedDate = dateKey()
    @State private var search = ""
    @State private var editor: HabitsEditor?
    @State private var applyingPlan = false
    @State private var expandedGoalPlans: Set<String> = []
    @State private var finishingActivities: Set<String> = []

    private enum Sub: String, CaseIterable {
        case myDay = "My Day"
        case goals = "Goals"
        case activities = "Activities"
        case routines = "Routines"
    }

    private enum HabitsEditor: Identifiable {
        case routine(Habit?)
        case activity(ActivityItem?)
        case goal(Goal?)
        case plan
        var id: String {
            switch self {
            case .routine(let value): "routine-\(value?.id ?? "new")"
            case .activity(let value): "activity-\(value?.id ?? "new")"
            case .goal(let value): "goal-\(value?.id ?? "new")"
            case .plan: "plan"
            }
        }
    }

    private var behaviorGoals: [Goal] {
        store.data.goals.filter { $0.source.isEmpty || $0.source == "behavior" || $0.source == "journal" }
    }

    var body: some View {
        let today = dateKey()
        let items = buildMyDayItems(from: store.data, date: selectedDate, plan: store.appliedPlans[selectedDate], events: calendar.events)
        let progress = dayProgress(from: items)
        let sprints = items.filter { $0.kind == "focus" }
        let streak = habitStreak(from: store.data, today: today)
        let timed = items.filter { $0.time != nil }
        let applied = store.appliedPlans[selectedDate]

        VStack(spacing: 0) {
            NightHeader(
                tab: .habits,
                eyebrow: "Habits · \(headerDate(selectedDate))",
                onOpenProfile: onOpenProfile
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Sub.allCases, id: \.self) { item in
                        NightChip(label: item.rawValue, on: sub == item) {
                            sub = item
                            search = ""
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch sub {
                    case .myDay:
                        myDayPane(
                            items: items,
                            timed: timed,
                            progress: progress,
                            sprints: sprints,
                            streak: streak,
                            applied: applied
                        )
                    case .goals:
                        goalsPane
                    case .activities:
                        activitiesPane
                    case .routines:
                        routinesPane
                    }
                }
                .padding(.bottom, 108)
            }
            .refreshable {
                await store.refresh()
                await calendar.refresh(api: session.api)
            }
        }
        .background(Theme.bg)
        .sheet(item: $editor) { item in
            editorSheet(item)
                .preferredColorScheme(.dark)
        }
        .task {
            await calendar.refresh(api: session.api)
            await notifications.refreshAuthorization()
            if notifications.isEnabled, notifications.authorization == .notDetermined {
                _ = await notifications.requestAccess()
            }
            await notifications.sync(data: store.data, plans: store.appliedPlans, events: calendar.events)
            await usage.refresh(store: store)
        }
    }

    @ViewBuilder
    private func editorSheet(_ item: HabitsEditor) -> some View {
        switch item {
        case .routine(let habit):
            RoutineEditor(
                existing: habit,
                goals: behaviorGoals,
                routineCounts: Dictionary(grouping: store.data.habits.compactMap(\.goalId), by: { $0 }).mapValues(\.count),
                onSave: { saved in
                    Task { await store.upsertHabit(saved) }
                },
                onDelete: habit == nil ? nil : { saved in
                    Task { await store.deleteHabit(id: saved.id) }
                }
            )
            .id(habit?.id ?? "new")
        case .activity(let activity):
            ActivityEditor(
                existing: activity,
                defaultBucket: activity?.bucket ?? "someday",
                defaultDue: selectedDate,
                goals: behaviorGoals,
                onSave: { saved in
                    Task { await store.upsertActivity(saved) }
                },
                onDelete: activity == nil ? nil : { saved in
                    Task { await store.deleteActivity(id: saved.id) }
                }
            )
            .id(activity?.id ?? "new")
        case .goal(let goal):
            GoalEditor(
                existing: goal,
                onSave: { saved in
                    Task { await store.upsertGoal(saved) }
                },
                onDelete: goal == nil ? nil : { saved in
                    Task { await store.deleteGoal(id: saved.id) }
                }
            )
            .id(goal?.id ?? "new")
        case .plan:
            planSheet
        }
    }

    private var planSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    NightKicker(text: "My Day", color: Theme.lime)
                    Text("Plan \(headerDate(selectedDate))")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.text)
                }
                Spacer()
                Button("CLOSE") { editor = nil }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.muted)
            }
            .padding(16)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Guardian builds a minute-by-minute day from your goals, routines, calendar, and recovery.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                    if let sleep = health.summary?.lastNightSleepHours {
                        Text("Last night \(String(format: "%.1f", sleep))h sleep")
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.lime)
                    }
                    ForEach(planChoices, id: \.id) { choice in
                        Button {
                            applyPlan(choice.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(choice.label)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                Text(choice.tagline)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .overlay {
                                Rectangle().stroke(
                                    store.appliedPlans[selectedDate]?.intensity == choice.id ? Theme.lime : Theme.hairlineStrong,
                                    lineWidth: 1
                                )
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(applyingPlan)
                    }
                    if store.appliedPlans[selectedDate] != nil {
                        HStack(spacing: 8) {
                            NightAction(label: "Recreate") {
                                recreateDayPlan()
                            }
                            NightAction(label: "Delete plan", solid: false) {
                                store.clearDayPlan(date: selectedDate)
                                editor = nil
                            }
                        }
                    }
                    if applyingPlan {
                        Text("Applying…")
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.quiet)
                    }
                }
                .padding(16)
                .padding(.bottom, 40)
            }
        }
        .background(Theme.bg)
    }

    private var planChoices: [(id: String, label: String, tagline: String)] {
        [
            ("recovery", "Recovery", "Protect rest. One meaningful goal push."),
            ("balanced", "Balanced", "A couple of goal sessions, with short breaks between them."),
            ("ambitious", "Ambitious", "More goal work, still broken up with short breaks.")
        ]
    }

    private func applyPlan(_ intensity: String) {
        applyingPlan = true
        Task {
            await store.applyDayPlan(
                intensity: intensity,
                date: selectedDate,
                events: calendar.events,
                health: health.summary
            )
            applyingPlan = false
            editor = nil
        }
    }

    private func recreateDayPlan() {
        applyingPlan = true
        Task {
            await store.recreateDayPlan(
                date: selectedDate,
                events: calendar.events,
                health: health.summary
            )
            applyingPlan = false
            editor = nil
        }
    }

    @ViewBuilder
    private func myDayPane(
        items: [DayItem],
        timed: [DayItem],
        progress: (done: Int, total: Int),
        sprints: [DayItem],
        streak: Int,
        applied: AppliedDayPlan?
    ) -> some View {
        let checklist = items.filter { $0.completable && $0.kind != "sleep" }
        let pct = progress.total > 0 ? Int((Double(progress.done) / Double(progress.total) * 100).rounded()) : 0

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    selectedDate = addDays(selectedDate, -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                VStack(spacing: 2) {
                    Text(selectedDate == dateKey() ? "Today" : headerDate(selectedDate))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.text)
                    Text(headerDate(selectedDate))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
                Button {
                    selectedDate = addDays(selectedDate, 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(streak > 0 ? "\(streak)-day streak" : "No streak")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.lime)
                    if !sprints.isEmpty {
                        Text("\(sprints.filter(\.completed).count)/\(sprints.count) focus")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.amber)
                    }
                }
            }
            .padding(12)
            .instrumentCard()

            weekScrubber
                .instrumentCard()

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    NightKicker(text: "Protocol completion")
                    Text("\(progress.done)/\(max(progress.total, 0))  (\(pct)%)")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.text)
                }
                Spacer()
                Button {
                    sub = .routines
                } label: {
                    Text("Manage routines")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.lime)
                }
                .buttonStyle(.plain)
                Button {
                    editor = .plan
                } label: {
                    Text("Plan")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.bg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.lime))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            if let applied {
                HStack(spacing: 12) {
                    Button { editor = .plan } label: {
                        NightKicker(text: "\(applied.intensity.capitalized) plan · \(applied.restMinutes)m rest", color: Theme.lime)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button("Recreate") { recreateDayPlan() }
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.lime)
                        .disabled(applyingPlan)
                    Button("Delete") { store.clearDayPlan(date: selectedDate) }
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.coral)
                }
                .padding(12)
                .instrumentCard()
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    NightKicker(text: "My day checklist // execution matrix", color: Theme.lime)
                    Spacer()
                    Text(TimeZone.current.abbreviation() ?? "LOCAL")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                if checklist.isEmpty && timed.isEmpty {
                    Text(calendar.isConnected
                         ? "Nothing scheduled for this day. Tap Plan to have Guardian build a day from your goals, routines, calendar, and recovery."
                         : "Nothing scheduled for this day. Tap Plan, add a routine or activity, or connect Google Calendar in Profile.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(checklist.isEmpty ? timed : checklist) { item in
                        Button {
                            Task { await store.toggleDayItem(item, date: selectedDate) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.completed ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 18))
                                    .foregroundStyle(item.completed ? Theme.lime : Theme.faint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(item.completed ? Theme.faint : Theme.text)
                                        .strikethrough(item.completed)
                                        .lineLimit(1)
                                    Text(checklistMeta(item))
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Text(item.completed ? "Done" : "Pending")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .textCase(.uppercase)
                                    .foregroundStyle(item.completed ? Theme.lime : Theme.dim)
                            }
                            .padding(12)
                            .background(Theme.bgRaised)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8).stroke(Theme.hairline, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            stakesBay
            consistencyBay
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func checklistMeta(_ item: DayItem) -> String {
        let clock = item.time.flatMap { minutesFromClock($0) }.map(formatClockLabel) ?? "Anytime"
        let length = formatDurationMinutes(item.durationMinutes)
        if length == "—" || length.isEmpty { return clock }
        return "\(clock) · \(length)"
    }

    private var stakesBay: some View {
        let habitStake = store.data.habits.first { $0.stake != nil }
        let goal = behaviorGoals.first { $0.stake != nil } ?? behaviorGoals.first { !$0.completed }
        if let habitStake {
            return AnyView(habitStakeCard(habitStake))
        }
        return AnyView(goalStakeCard(goal))
    }

    private func habitStakeCard(_ habit: Habit) -> some View {
        Button { editor = .routine(habit) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Active habit stake")
                            .font(TypeScale.kicker)
                            .tracking(1.4)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.muted)
                        Text(habit.name)
                            .font(TypeScale.headlineSm)
                            .foregroundStyle(Theme.text)
                    }
                    Spacer()
                    StatusBadge(text: habit.stake?.isLocked() == true ? "Locked" : "Set", color: Theme.amber)
                }
                if let stake = habit.stake {
                    let due = stakeIsDue(
                        on: dateKey(),
                        startsOn: stake.startsOn,
                        pattern: habit.repeat,
                        weekdayTarget: habit.repeatWeekday,
                        weekdays: habit.repeatWeekdays
                    )
                    Text(stakeMoney(stake.stakeCents))
                        .font(TypeScale.display)
                        .foregroundStyle(Theme.coral)
                    if due {
                        Text(stake.proofLine)
                            .font(TypeScale.bodySm)
                            .foregroundStyle(Theme.muted)
                        if let note = StakeWatch.shared.note(kind: "routine", id: habit.id) {
                            if let health = note.health {
                                Text(health)
                                    .font(TypeScale.bodySm)
                                    .foregroundStyle(Theme.lime)
                            }
                            if let place = note.place {
                                Text(place)
                                    .font(TypeScale.bodySm)
                                    .foregroundStyle(note.placeHit == true ? Theme.lime : Theme.amber)
                            }
                        }
                    } else {
                        Text(dateKey() < stake.startsOn ? "Not started" : "Off today")
                            .font(TypeScale.bodySm)
                            .foregroundStyle(Theme.amber)
                        Text("\(stake.proofLine) · \(repeatLabel(habit.repeat, weekday: habit.repeatWeekday, weekdays: habit.repeatWeekdays))")
                            .font(TypeScale.bodySm)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(14)
        .instrumentCard()
    }

    private func goalStakeCard(_ goal: Goal?) -> some View {
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Stakes & accountability", color: Theme.amber)
                Spacer()
                if goal?.stake != nil {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.amber)
                }
            }
            if let goal {
                Button { editor = .goal(goal) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                NightKicker(text: "Active commitment")
                                Text(goal.title)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            StatusBadge(text: goal.completed ? "Done" : "On track", color: Theme.lime)
                        }
                        if let stake = goal.stake {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    NightKicker(text: "Forfeit risk")
                                    Text(stakeMoney(stake.stakeCents))
                                        .font(.system(size: 28, weight: .semibold))
                                        .foregroundStyle(Theme.coral)
                                    Text(stake.proofLine)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.muted)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    NightKicker(text: "Audit deadline")
                                    Text(stake.lockLabel ?? "Open")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                        } else {
                            Text("No stake locked. Open this goal to put money on the commitment.")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                                .multilineTextAlignment(.leading)
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                Button { editor = .goal(nil) } label: {
                    Text("No active commitment. Lock a goal and a stake.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .instrumentCard()
    }

    private var consistencyBay: some View {
        let routines = Array(store.data.habits.prefix(6))
        let days = (0 ..< 7).map { addDays(dateKey(), -6 + $0) }
        let letters = days.map { weekdayShort($0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Habits consistency // 7-day")
                Spacer()
                let hits = routines.reduce(0) { total, habit in
                    total + days.filter { day in
                        store.data.dayCompletions.contains { $0.kind == "routine" && $0.refId == habit.id && $0.date == day }
                    }.count
                }
                let possible = max(routines.count * 7, 1)
                Text("\(Int((Double(hits) / Double(possible) * 100).rounded()))%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.lime)
            }
            if routines.isEmpty {
                Text("Routines you add show up here as a week matrix.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            } else {
                HStack {
                    Text("Routine")
                        .frame(width: 88, alignment: .leading)
                    ForEach(Array(letters.enumerated()), id: \.offset) { _, letter in
                        Text(String(letter.prefix(1)))
                            .frame(maxWidth: .infinity)
                    }
                }
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(Theme.muted)
                ForEach(routines) { habit in
                    HStack {
                        Text(habit.name)
                            .lineLimit(1)
                            .frame(width: 88, alignment: .leading)
                            .foregroundStyle(Theme.text)
                        ForEach(days, id: \.self) { day in
                            let on = store.data.dayCompletions.contains { $0.kind == "routine" && $0.refId == habit.id && $0.date == day }
                            RoundedRectangle(cornerRadius: 2)
                                .fill(on ? Theme.lime : Theme.text.opacity(0.12))
                                .frame(width: 14, height: 14)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .font(.system(size: 12))
                }
            }
        }
        .padding(14)
        .instrumentCard()
    }

    private var goalsPane: some View {
        let query = search.lowercased()
        let filtered = behaviorGoals.filter { query.isEmpty || $0.title.lowercased().contains(query) }
        return VStack(alignment: .leading, spacing: 0) {
            searchBar {
                editor = .goal(nil)
            }
            weeklyCheckIn
            if filtered.isEmpty {
                Button {
                    editor = .goal(nil)
                } label: {
                    Text(behaviorGoals.isEmpty ? "+ Add your first goal" : "No matching goals")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.lime)
                        .frame(maxWidth: .infinity)
                        .padding(18)
                        .overlay { Rectangle().stroke(Theme.lime, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .padding(16)
            } else {
                ForEach(filtered) { goal in
                    Button {
                        editor = .goal(goal)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(goal.title)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                Spacer()
                                if let target = goal.targetValue {
                                    Text("\(formatGoalNumber(goal.currentValue)) / \(formatGoalNumber(target))\(goal.unit.map { " \($0)" } ?? "")")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                }
                            }
                            if let description = goal.description, !description.isEmpty {
                                Text(description)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.muted)
                                    .lineLimit(2)
                            }
                            NightMeter(
                                pct: goal.targetValue.map { $0 > 0 ? goal.currentValue / $0 * 100 : 0 } ?? 0,
                                color: Color(hex: goal.imageColor) ?? Theme.text.opacity(0.45)
                            )
                            if let due = goal.dueDate, !due.isEmpty {
                                Text("Target \(shortDateLabel(due))")
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.faint)
                            }
                            if let stake = goal.stake {
                                Text("\(stakeMoney(stake.stakeCents)) · \(stake.proofLine)")
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.amber)
                            }
                            if !goal.subgoals.isEmpty {
                                let finished = goal.subgoals.filter(\.done).count
                                Text("\(finished)/\(goal.subgoals.count) subgoals")
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.lime)
                                ForEach(goal.subgoals.prefix(3)) { subgoal in
                                    Text(subgoal.done ? "✓ \(subgoal.title)" : "· \(subgoal.title)")
                                        .font(.system(size: 13))
                                        .strikethrough(subgoal.done)
                                        .foregroundStyle(subgoal.done ? Theme.faint : Theme.muted)
                                }
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Color(hex: goal.imageColor) ?? Theme.lime)
                                .frame(width: 3)
                        }
                        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Edit") { editor = .goal(goal) }
                        if store.data.goalPlans.contains(where: { $0.id == goal.id }) {
                            Button("Delete plan", role: .destructive) { store.deleteGoalPlan(goalId: goal.id) }
                        }
                        if goal.stake?.isLocked() == true {
                            Button(goal.stake?.lockLabel ?? "Locked") {}
                        } else {
                            Button("Delete goal", role: .destructive) {
                                Task { await store.deleteGoal(id: goal.id) }
                            }
                        }
                    }
                    goalPlanBlock(goal)
                }
            }
        }
    }

    private var weeklyCheckIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            NightKicker(text: "Weekly check-in")
            Text("Guardian asks how habits and goals went every \(weekdayName(store.data.weeklyCheckInWeekday)).")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0 ..< 7, id: \.self) { day in
                        NightChip(label: String(weekdayName(day).prefix(3)), on: store.data.weeklyCheckInWeekday == day) {
                            store.setWeeklyCheckInWeekday(day)
                            Task {
                                await notifications.sync(
                                    data: store.data,
                                    plans: store.appliedPlans,
                                    events: calendar.events
                                )
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    @ViewBuilder
    private func goalPlanBlock(_ goal: Goal) -> some View {
        let plan = store.data.goalPlans.first { $0.id == goal.id }
        let open = expandedGoalPlans.contains(goal.id)
        let today = dateKey()
        if let plan {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Button {
                        toggleGoalPlan(goal.id)
                    } label: {
                        HStack {
                            NightKicker(
                                text: "Weekly plan · \(plan.completedCount)/\(plan.steps.count)",
                                color: Theme.lime
                            )
                            Spacer(minLength: 8)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if open {
                        Button("Delete") { store.deleteGoalPlan(goalId: goal.id) }
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.coral)
                    }
                    Button {
                        toggleGoalPlan(goal.id)
                    } label: {
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                }

                if open {
                    ForEach(plan.steps) { step in
                        goalPlanStepRow(goalId: goal.id, step: step, current: step.covers(today))
                    }
                } else if let focus = plan.focusedStep(on: today) {
                    goalPlanStepRow(goalId: goal.id, step: focus, current: focus.covers(today), compact: true)
                    if plan.steps.count > 1 {
                        Button {
                            toggleGoalPlan(goal.id)
                        } label: {
                            Text("\(plan.steps.count - 1) more weeks")
                                .font(TypeScale.kicker)
                                .foregroundStyle(Theme.faint)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private func toggleGoalPlan(_ goalId: String) {
        withAnimation(.easeInOut(duration: 0.18)) {
            if expandedGoalPlans.contains(goalId) {
                expandedGoalPlans.remove(goalId)
            } else {
                expandedGoalPlans.insert(goalId)
            }
        }
    }

    private func goalPlanStepRow(goalId: String, step: GoalPlanStep, current: Bool, compact: Bool = false) -> some View {
        Button {
            store.toggleGoalPlanStep(goalId: goalId, stepId: step.id)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Rectangle()
                        .stroke(step.done ? Theme.lime : Theme.text.opacity(0.4), lineWidth: 1)
                        .background(step.done ? Theme.lime : Color.clear)
                        .frame(width: 18, height: 18)
                    if step.done {
                        Text("✓").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.bg)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(step.title)
                            .font(.system(size: 14, weight: .medium))
                            .strikethrough(step.done)
                            .foregroundStyle(step.done ? Theme.faint : Theme.text)
                        if current {
                            NightKicker(text: "This week", color: Theme.lime)
                        }
                    }
                    if let detail = step.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(compact ? 2 : nil)
                    }
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    private var activitiesPane: some View {
        let query = search.lowercased()
        let filtered = store.data.activities
            .filter { !DayPlanEngine.isPlanGenerated($0) }
            .filter { query.isEmpty || $0.title.lowercased().contains(query) }
        let someday = filtered.filter { $0.bucket == "someday" && !isActivityCompleted($0, in: store.data) }
        let scheduled = filtered.filter { $0.bucket != "someday" && !isActivityCompleted($0, in: store.data) }
        let completed = filtered.filter { isActivityCompleted($0, in: store.data) }
        return VStack(alignment: .leading, spacing: 0) {
            searchBar {
                editor = .activity(nil)
            }
            if filtered.isEmpty {
                Button {
                    editor = .activity(nil)
                } label: {
                    Text(store.data.activities.filter { !DayPlanEngine.isPlanGenerated($0) }.isEmpty
                         ? "+ Add your first activity"
                         : "No matching activities")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.lime)
                        .frame(maxWidth: .infinity)
                        .padding(18)
                        .overlay { Rectangle().stroke(Theme.lime, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .padding(16)
            } else {
                activitySection("Someday", items: someday, empty: "Nothing parked for someday")
                activitySection("Scheduled", items: scheduled, empty: "Nothing scheduled")
                activitySection("Completed", items: completed, empty: "Nothing completed yet")
            }
        }
    }

    private func activitySection(_ title: String, items: [ActivityItem], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                NightKicker(text: title, color: title == "Completed" ? Theme.muted : Theme.lime)
                Spacer()
                Text("\(items.count)")
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.quiet)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 4)
            if items.isEmpty {
                Text(empty)
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            } else {
                ForEach(items) { activity in
                    activityRow(activity)
                }
            }
        }
    }

    private func activityRow(_ activity: ActivityItem) -> some View {
        let done = isActivityCompleted(activity, in: store.data) || finishingActivities.contains(activity.id)
        return HStack(alignment: .top, spacing: 12) {
            Button {
                markActivity(activity)
            } label: {
                checkmark(done)
            }
            .buttonStyle(.plain)
            Button {
                editor = .activity(activity)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(activity.title)
                            .font(.system(size: 16, weight: .medium))
                            .strikethrough(done)
                            .foregroundStyle(done ? Theme.faint : Theme.text)
                        Spacer()
                        Text(activity.priority.label.uppercased())
                            .font(TypeScale.kicker)
                            .foregroundStyle(activity.priority == .high ? Theme.lime : Theme.dim)
                    }
                    if let note = activity.userNote, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                    }
                    Text(activityMeta(activity))
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.faint)
                    if usage.isTracking(activity.id) {
                        Text(usage.statusLabel(for: activity.id))
                            .font(TypeScale.kicker)
                            .foregroundStyle(usage.metTarget(activity.id) ? Theme.lime : Theme.amber)
                    }
                    if !activity.subtasks.isEmpty {
                        ForEach(activity.subtasks.prefix(4)) { item in
                            Text("· \(item.title)")
                                .font(.system(size: 13))
                                .foregroundStyle(item.done ? Theme.faint : Theme.muted)
                                .strikethrough(item.done)
                        }
                    }
                    if !activity.tags.isEmpty {
                        Text(activity.tags.joined(separator: " · "))
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.lime.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .contextMenu {
            Button("Edit") { editor = .activity(activity) }
            if activity.stake?.isLocked() == true {
                Button(activity.stake?.lockLabel ?? "Locked") {}
            } else {
                Button("Delete", role: .destructive) {
                    Task { await store.deleteActivity(id: activity.id) }
                }
            }
        }
    }

    private var routinesPane: some View {
        let query = search.lowercased()
        let filtered = store.data.habits.filter { query.isEmpty || $0.name.lowercased().contains(query) }
        let periods: [DayPeriod] = [.morning, .afternoon, .evening, .anytime]
        return VStack(alignment: .leading, spacing: 0) {
            searchBar {
                editor = .routine(nil)
            }
            sleepSection

            if filtered.isEmpty {
                Button {
                    editor = .routine(nil)
                } label: {
                    Text(store.data.habits.isEmpty ? "+ Add your first routine" : "No matching routines")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.lime)
                        .frame(maxWidth: .infinity)
                        .padding(18)
                        .overlay { Rectangle().stroke(Theme.lime, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .padding(16)
            } else {
                ForEach(periods, id: \.self) { period in
                    let items = filtered.filter { $0.resolvedPeriod == period }
                    if !items.isEmpty || period == .morning {
                        HStack {
                            NightKicker(text: period.label, color: period == .evening ? Theme.muted : period == .afternoon ? Theme.lime : Theme.amber)
                            Spacer()
                            Text("\(items.count)")
                                .font(TypeScale.kicker)
                                .foregroundStyle(Theme.quiet)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                        .padding(.bottom, 4)
                        if items.isEmpty {
                            Text("No \(period.label.lowercased()) routines")
                                .font(TypeScale.body)
                                .foregroundStyle(Theme.muted)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 8)
                        } else {
                            ForEach(items) { habit in
                                routineRow(habit)
                            }
                        }
                    }
                }
            }
        }
    }

    private func searchBar(add: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            NightField(title: "Search", text: $search)
            Button(action: add) {
                Text("+")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.bg)
                    .frame(width: 40, height: 40)
                    .background(Theme.lime)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func routineRow(_ habit: Habit) -> some View {
        Button {
            editor = .routine(habit)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(habit.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Text(habit.priority.label.uppercased())
                        .font(TypeScale.kicker)
                        .foregroundStyle(habit.priority == .high ? Theme.lime : Theme.dim)
                }
                if let note = habit.userNote, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                }
                Text(routineMeta(habit))
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.faint)
                if usage.isTracking(habit.id) {
                    Text(usage.statusLabel(for: habit.id))
                        .font(TypeScale.kicker)
                        .foregroundStyle(usage.metTarget(habit.id) ? Theme.lime : Theme.amber)
                }
                if !habit.subtasks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(habit.subtasks.prefix(4)) { item in
                            Text("· \(item.title)")
                                .font(.system(size: 13))
                                .foregroundStyle(item.done ? Theme.faint : Theme.muted)
                                .strikethrough(item.done)
                        }
                    }
                }
                if !habit.tags.isEmpty {
                    Text(habit.tags.joined(separator: " · "))
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.lime.opacity(0.8))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit") { editor = .routine(habit) }
            Button("Delete", role: .destructive) {
                Task { await store.deleteHabit(id: habit.id) }
            }
        }
    }

    private func routineMeta(_ habit: Habit) -> String {
        var parts = [repeatLabel(habit.repeat, weekday: habit.repeatWeekday, weekdays: habit.repeatWeekdays)]
        if let time = habit.time, !time.isEmpty {
            parts.append(time)
        } else if habit.resolvedPeriod != .anytime {
            parts.append(habit.resolvedPeriod.label)
        }
        if let duration = habit.durationMinutes { parts.append(formatDurationMinutes(duration)) }
        if habit.focusSettings != nil { parts.append("focus") }
        if let verification = habit.verification, verification.locationOn || verification.appTimeOn {
            parts.append(verification.label)
        }
        if let location = habit.location, !location.isEmpty { parts.append(location) }
        parts.append(habit.type.rawValue)
        return parts.joined(separator: " · ")
    }

    private func activityMeta(_ activity: ActivityItem) -> String {
        var parts = [activityListMeta(activity)]
        if let time = activity.time, !time.isEmpty {
            parts.append(time)
        } else if activity.resolvedPeriod != .anytime {
            parts.append(activity.resolvedPeriod.label)
        }
        if let duration = activity.durationMinutes { parts.append(formatDurationMinutes(duration)) }
        if activity.focusSettings != nil { parts.append("focus") }
        if let stake = activity.stake {
            parts.append(stake.proofLine)
        }
        if let verification = activity.verification, verification.locationOn || verification.appTimeOn {
            parts.append(verification.label)
        }
        if let location = activity.location, !location.isEmpty { parts.append(location) }
        return parts.joined(separator: " · ")
    }

    private var weekScrubber: some View {
        let days = weekDays(around: selectedDate)
        return HStack(spacing: 0) {
            Button {
                selectedDate = addDays(selectedDate, -7)
            } label: {
                Text("‹").foregroundStyle(Theme.faint).frame(width: 34)
            }
            ForEach(days, id: \.self) { day in
                let on = day == selectedDate
                let scheduled = dayIsScheduled(day)
                Button {
                    selectedDate = day
                } label: {
                    VStack(spacing: 4) {
                        Text(weekdayShort(day))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .tracking(0.8)
                        Text(day.suffix(2))
                            .font(.system(size: 15, weight: on ? .medium : .regular))
                        Circle()
                            .fill(scheduled ? (on ? Theme.bg : Theme.lime) : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .foregroundStyle(on ? Theme.bg : (scheduled ? Theme.lime : Theme.faint))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(on ? Theme.lime : Color.clear)
                }
                .buttonStyle(.plain)
            }
            Button {
                selectedDate = addDays(selectedDate, 7)
            } label: {
                Text("›").foregroundStyle(Theme.faint).frame(width: 34)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func markActivity(_ activity: ActivityItem) {
        if finishingActivities.contains(activity.id) { return }
        if isActivityCompleted(activity, in: store.data) {
            Task { await store.toggleActivityComplete(activity) }
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            finishingActivities.insert(activity.id)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            await store.toggleActivityComplete(activity)
            finishingActivities.remove(activity.id)
        }
    }

    private var sleepSection: some View {
        let wake = store.data.habits.first { ScheduleLayout.isWakeTitle($0.name) }
        let bed = store.data.habits.first { ScheduleLayout.isSleepTitle($0.name) }
        let inBed = minutesInBed(bed: bed?.time, wake: wake?.time)
        return VStack(alignment: .leading, spacing: 14) {
            NightKicker(text: "Sleep", color: Theme.ice)
            Text("Wake up and bedtime anchor the rest of the day.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            HStack(alignment: .top, spacing: 8) {
                sleepClock(title: "Wake up", wake: true, habit: wake, color: wake == nil ? Theme.lime : wakeTint(inBed))
                VStack(spacing: 4) {
                    Text(inBed.map { formatDurationMinutes($0) } ?? "—")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("in bed")
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.dim)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                sleepClock(title: "Bedtime", wake: false, habit: bed, color: Theme.ice)
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func sleepClock(title: String, wake: Bool, habit: Habit?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.dim)
            Text(clockLabel(habit?.time))
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if habit == nil {
                Button("Set") {
                    let date = Calendar.current.date(from: DateComponents(hour: wake ? 7 : 22, minute: wake ? 0 : 30)) ?? Date()
                    let created = sleepHabit(wake: wake, time: date)
                    Task { await store.upsertHabit(created) }
                }
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.bg)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.lime)
                .buttonStyle(.plain)
            } else {
                DatePicker(
                    title,
                    selection: Binding(
                        get: { dateFromClock(habit?.time, fallbackHour: wake ? 7 : 22, fallbackMinute: wake ? 0 : 30) },
                        set: { newValue in
                            let next = sleepHabit(wake: wake, time: newValue)
                            Task { await store.upsertHabit(next) }
                        }
                    ),
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .colorScheme(.dark)
                .tint(wake ? Theme.lime : Theme.ice)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func clockLabel(_ clock: String?) -> String {
        guard let minute = minutesFromClock(clock) else { return "—" }
        return formatClockLabel(minute)
    }

    private func minutesInBed(bed: String?, wake: String?) -> Int? {
        guard let bed = minutesFromClock(bed), let wake = minutesFromClock(wake) else { return nil }
        var span = wake - bed
        if span <= 0 { span += 24 * 60 }
        return span
    }

    private func wakeTint(_ minutes: Int?) -> Color {
        guard let minutes, minutes < 6 * 60 else { return Theme.lime }
        return Theme.amber
    }

    private func sleepHabit(wake: Bool, time: Date) -> Habit {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let clock = formatter.string(from: time)
        if var habit = store.data.habits.first(where: { wake ? ScheduleLayout.isWakeTitle($0.name) : ScheduleLayout.isSleepTitle($0.name) }) {
            habit.time = clock
            habit.period = wake ? DayPeriod.morning.rawValue : DayPeriod.evening.rawValue
            if habit.durationMinutes == nil { habit.durationMinutes = 15 }
            if habit.repeat == .none { habit.repeat = .daily }
            return habit
        }
        return Habit(
            id: newId(),
            name: wake ? "Wake up" : "Go to sleep",
            type: .positive,
            note: nil,
            repeat: .daily,
            repeatWeekday: nil,
            repeatWeekdays: [],
            time: clock,
            durationMinutes: 15,
            period: wake ? DayPeriod.morning.rawValue : DayPeriod.evening.rawValue,
            location: nil,
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
    }

    private func dateFromClock(_ clock: String?, fallbackHour: Int, fallbackMinute: Int) -> Date {
        let fallback = Calendar.current.date(from: DateComponents(hour: fallbackHour, minute: fallbackMinute)) ?? Date()
        guard let minutes = minutesFromClock(clock) else { return fallback }
        return Calendar.current.date(from: DateComponents(hour: minutes / 60, minute: minutes % 60)) ?? fallback
    }

    private func dayIsScheduled(_ day: String) -> Bool {
        if calendar.events.contains(where: { $0.localDayKey == day }) { return true }
        let items = buildMyDayItems(
            from: store.data,
            date: day,
            plan: store.appliedPlans[day],
            events: calendar.events
        )
        return items.contains { $0.kind != "sleep" && $0.kind != "relaxation" }
    }

    private func checkmark(_ done: Bool) -> some View {
        ZStack {
            Rectangle()
                .stroke(done ? Theme.lime : Theme.text.opacity(0.4), lineWidth: 1)
                .background(done ? Theme.lime : Color.clear)
                .frame(width: 22, height: 22)
            if done {
                Text("✓").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.bg)
            }
        }
        .frame(width: 22)
    }

    private func formatGoalNumber(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
    }

    private func weekDays(around key: String) -> [String] {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: key) else { return [key] }
        let start = Calendar.current.date(from: Calendar.current.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)) ?? date
        return (0 ..< 7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }.map(dateKey)
    }

    private func weekdayShort(_ key: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: key) else { return "" }
        return date.formatted(.dateTime.weekday(.abbreviated)).uppercased()
    }

    private func headerDate(_ key: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: key) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
