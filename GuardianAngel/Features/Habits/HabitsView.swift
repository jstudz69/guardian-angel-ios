import SwiftUI

struct HabitsView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(SessionStore.self) private var session
    @Environment(HabitNotificationStore.self) private var notifications
    @State private var sub: Sub = .myDay
    @State private var newName = ""
    @State private var newTime = ""
    @State private var newLocation = ""
    @State private var newDuration = ""
    @State private var newRepeat: RepeatPattern = .daily
    @State private var selectedDate = dateKey()
    @State private var optimizeFocus = false
    @State private var scheduleBreak = false
    @State private var breakAfterSprints = "4"
    @State private var breakMinutes = "15"

    private enum Sub: String, CaseIterable {
        case myDay = "My Day"
        case goals = "Goals"
        case todo = "ToDo"
        case routines = "Routines"
    }

    var body: some View {
        let today = dateKey()
        let items = buildMyDayItems(from: store.data, date: selectedDate, plan: store.appliedPlans[selectedDate], events: calendar.events)
        let progress = dayProgress(from: items)
        let sprints = items.filter { $0.kind == "focus" }
        let todos = store.data.activities.filter { !DayPlanEngine.isPlanGenerated($0) }
        let streak = habitStreak(from: store.data, today: today)
        let anytime = items.filter { $0.time == nil && $0.kind != "calendar" }
        let allDay = items.filter { $0.kind == "calendar" && $0.time == nil }
        let timed = items.filter { $0.time != nil }

        VStack(spacing: 0) {
            NightHeader(
                tab: .habits,
                eyebrow: "Habits · \(headerDate(selectedDate))",
                onOpenProfile: onOpenProfile
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Sub.allCases, id: \.self) { item in
                        Button {
                            sub = item
                        } label: {
                            Text(item.rawValue)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .tracking(1.0)
                                .textCase(.uppercase)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .foregroundStyle(sub == item ? Theme.lime : Theme.muted)
                                .overlay {
                                    Rectangle().stroke(sub == item ? Theme.lime : Color.clear, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch sub {
                    case .myDay:
                        weekScrubber
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(progress.done)")
                                .font(.system(size: 34, weight: .medium))
                            + Text("/\(max(progress.total, 0))")
                                .font(.system(size: 34, weight: .medium))
                                .foregroundColor(Theme.text.opacity(0.35))
                            VStack(alignment: .leading, spacing: 4) {
                                NightKicker(text: streak > 0 ? "\(streak)-day streak" : "no streak", color: Theme.lime)
                                if !sprints.isEmpty {
                                    NightKicker(
                                        text: "\(sprints.filter(\.completed).count)/\(sprints.count) focus",
                                        color: Theme.amber
                                    )
                                }
                            }
                            Spacer()
                            NightSegments(filled: progress.total == 0 ? 0 : Int((Double(progress.done) / Double(max(progress.total, 1)) * 5).rounded()), total: 5)
                                .frame(width: 96)
                        }
                        .foregroundStyle(Theme.text)
                        .padding(20)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                        if items.isEmpty {
                            Text(calendar.isConnected
                                 ? "Nothing scheduled for this day. Add a routine or ToDo, or wait for calendar events to sync."
                                 : "Nothing scheduled for this day. Add a routine or ToDo, or connect Google Calendar in Profile.")
                                .font(TypeScale.body)
                                .foregroundStyle(Theme.muted)
                                .padding(20)
                        } else {
                            if !allDay.isEmpty {
                                HStack {
                                    NightKicker(text: "All day", color: Theme.ice)
                                    Spacer()
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 12)
                                .padding(.bottom, 4)
                                ForEach(allDay) { item in
                                    habitRow(item)
                                }
                            }
                            if !anytime.isEmpty {
                                HStack {
                                    NightKicker(text: "Anytime", color: Theme.amber)
                                    Spacer()
                                    Text("\(anytime.filter { !$0.completed }.count) open")
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.quiet)
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 12)
                                .padding(.bottom, 4)
                                ForEach(anytime) { item in
                                    habitRow(item)
                                }
                            }
                            if !timed.isEmpty {
                                HStack {
                                    NightKicker(text: "Day", color: Theme.lime)
                                    Spacer()
                                    Text(headerDate(selectedDate).uppercased())
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.quiet)
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 14)
                                .padding(.bottom, 8)
                                DayTimelineView(date: selectedDate, items: timed, events: calendar.events) { item in
                                    Task { await store.toggleDayItem(item, date: selectedDate) }
                                }
                                .padding(.top, 4)
                                .padding(.bottom, 12)
                            }
                        }
                    case .goals:
                        addBar("New goal") { title in
                            Task { await store.addGoal(title: title) }
                        }
                        ForEach(store.data.goals) { goal in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(goal.title)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                    Spacer()
                                    if let target = goal.targetValue {
                                        Text("\(Int(goal.currentValue)) / \(Int(target))")
                                            .font(.system(size: 17, weight: .medium))
                                            .foregroundStyle(Theme.text)
                                    }
                                }
                                NightMeter(pct: goal.targetValue.map { $0 > 0 ? goal.currentValue / $0 * 100 : 0 } ?? 0, color: Theme.text.opacity(0.45))
                            }
                            .padding(20)
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        if store.data.goals.isEmpty {
                            empty("No goals yet.")
                        }
                    case .todo:
                        addBar("New ToDo", showsSchedule: true, defaultRepeat: .none) { title in
                            let time = cleanedTime
                            let pattern = newRepeat == .daily ? RepeatPattern.none : newRepeat
                            let day = selectedDate
                            let location = cleanedLocation
                            let duration = parsedDuration
                            let note = encodedFocusNote
                            Task {
                                await store.addActivity(
                                    title: title,
                                    dueDate: day,
                                    time: time,
                                    durationMinutes: duration,
                                    repeat: pattern,
                                    note: note,
                                    location: location
                                )
                            }
                        }
                        ForEach(todos) { activity in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(activity.title)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                    Text(scheduleMeta(time: activity.time, duration: activity.durationMinutes, location: activity.location, focus: activity.focusSettings, extra: activity.bucket))
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.faint)
                                }
                                Spacer()
                                if let due = activity.dueDate {
                                    Text(due).font(TypeScale.kicker).foregroundStyle(Theme.dim)
                                }
                            }
                            .padding(20)
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        if todos.isEmpty {
                            empty("No ToDos yet.")
                        }
                    case .routines:
                        addBar("New routine", showsSchedule: true, defaultRepeat: .daily) { title in
                            let time = cleanedTime
                            let pattern = newRepeat
                            let location = cleanedLocation
                            let duration = parsedDuration
                            let note = encodedFocusNote
                            Task {
                                await store.addHabit(
                                    name: title,
                                    repeat: pattern,
                                    time: time,
                                    durationMinutes: duration,
                                    note: note,
                                    location: location
                                )
                            }
                        }
                        ForEach(store.data.habits) { habit in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(habit.name)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                    Text(scheduleMeta(time: habit.time, duration: habit.durationMinutes, location: habit.location, focus: habit.focusSettings, extra: habit.repeat.rawValue))
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.faint)
                                }
                                Spacer()
                                Text([habit.time, habit.repeat.rawValue].compactMap { $0 }.joined(separator: " · "))
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.faint)
                            }
                            .padding(20)
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        if store.data.habits.isEmpty {
                            empty("No routines yet.")
                        }
                    }
                }
                .padding(.bottom, 88)
            }
            .refreshable {
                await store.refresh()
                await calendar.refresh(api: session.api)
            }
        }
        .background(Theme.bg)
        .task {
            await calendar.refresh(api: session.api)
            await notifications.refreshAuthorization()
            if notifications.isEnabled, notifications.authorization == .notDetermined {
                _ = await notifications.requestAccess()
            }
            await notifications.sync(data: store.data, plans: store.appliedPlans, events: calendar.events)
        }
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
                let hasEvents = calendar.events.contains { $0.localDayKey == day }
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
                            .fill(hasEvents ? (on ? Theme.bg : Theme.lime) : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .foregroundStyle(on ? Theme.bg : Theme.faint)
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

    private func habitRow(_ item: DayItem) -> some View {
        let row = HStack(spacing: 13) {
            ZStack {
                if item.completable {
                    Rectangle()
                        .stroke(item.completed ? Theme.lime : Theme.text.opacity(0.4), lineWidth: 1)
                        .background(item.completed ? Theme.lime : Color.clear)
                        .frame(width: 22, height: 22)
                    if item.completed {
                        Text("✓").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.bg)
                    }
                } else {
                    Circle()
                        .fill(Color(hex: calendar.events.first { $0.id == item.id }?.backgroundColor) ?? Theme.ice)
                        .frame(width: 10, height: 10)
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 16, weight: item.completed ? .regular : .medium))
                    .strikethrough(item.completed)
                    .foregroundStyle(item.completed ? Theme.faint : Theme.text)
                Text(dayItemSubtitle(item))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(!item.completed && item.completable && itemPeriod(item) == "Evening" ? Theme.urgentFill : Color.clear)
        .overlay(alignment: .leading) {
            if !item.completed && item.completable && itemPeriod(item) == "Evening" {
                Rectangle().fill(Theme.lime).frame(width: 3)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }

        return Group {
            if item.completable {
                Button {
                    Task { await store.toggleDayItem(item, date: selectedDate) }
                } label: {
                    row
                }
                .buttonStyle(.plain)
            } else {
                row
            }
        }
    }

    private var cleanedTime: String? {
        let trimmed = newTime.trimmingCharacters(in: .whitespaces)
        return trimmed.count >= 4 ? trimmed : nil
    }

    private var cleanedLocation: String? {
        let trimmed = newLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var parsedDuration: Int? {
        let raw = newDuration.trimmingCharacters(in: .whitespaces)
        if let value = Int(raw), value > 0 { return max(10, min(value, 12 * 60)) }
        return optimizeFocus ? FocusEngine.defaultWindowMinutes : nil
    }

    private var encodedFocusNote: String? {
        guard optimizeFocus else { return nil }
        var settings = FocusSettings.pomodoro
        if scheduleBreak {
            settings.breakEverySprints = max(1, Int(breakAfterSprints) ?? 4)
            settings.breakMinutes = max(5, Int(breakMinutes) ?? 15)
        }
        return settings.marker
    }

    private func resetComposer() {
        newName = ""
        newTime = ""
        newLocation = ""
        newDuration = ""
        optimizeFocus = false
        scheduleBreak = false
        breakAfterSprints = "4"
        breakMinutes = "15"
    }

    private func addBar(_ placeholder: String, showsSchedule: Bool = false, defaultRepeat: RepeatPattern = .daily, save: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                NightField(title: placeholder, text: $newName)
                Button {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    save(name)
                    resetComposer()
                } label: {
                    Text("+")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Theme.bg)
                        .frame(width: 40, height: 40)
                        .background(Theme.lime)
                }
                .buttonStyle(.plain)
            }
            if showsSchedule {
                HStack(spacing: 8) {
                    ForEach([RepeatPattern.daily, .weekdays, .weekly, .none], id: \.self) { pattern in
                        NightChip(label: pattern.rawValue, on: newRepeat == pattern) { newRepeat = pattern }
                    }
                }
                NightField(title: "Time HH:MM", text: $newTime, keyboard: .numbersAndPunctuation)
                NightField(title: optimizeFocus ? "Duration min (120 if blank)" : "Duration min (optional)", text: $newDuration, keyboard: .numberPad)
                NightField(title: "Location (optional)", text: $newLocation)
                VStack(alignment: .leading, spacing: 8) {
                    NightChip(label: "Optimize for focus", on: optimizeFocus) {
                        optimizeFocus.toggle()
                        if !optimizeFocus { scheduleBreak = false }
                    }
                    if optimizeFocus {
                        NightChip(label: "Schedule break", on: scheduleBreak) { scheduleBreak.toggle() }
                    }
                }
                if optimizeFocus {
                    Text(scheduleBreak
                         ? "25m focus · 5m rest, skips meetings, then a longer break after the sprints you set. Duration is the full work window."
                         : "Splits into 25m focus and 5m rest, and skips calendar meetings in that window. Duration is the full work block — e.g. 480 for 8 hours.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if optimizeFocus, scheduleBreak {
                    HStack(spacing: 8) {
                        NightField(title: "Sprints before break", text: $breakAfterSprints, keyboard: .numberPad)
                        NightField(title: "Break minutes", text: $breakMinutes, keyboard: .numberPad)
                    }
                }
                Color.clear
                    .frame(height: 0)
                    .onAppear { newRepeat = defaultRepeat }
            }
        }
        .padding(16)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func scheduleMeta(time: String?, duration: Int?, location: String?, focus: FocusSettings?, extra: String?) -> String {
        var parts: [String] = []
        if let extra, !extra.isEmpty { parts.append(extra) }
        if let time, !time.isEmpty { parts.append(time) }
        if let duration { parts.append("\(duration)m") }
        if let focus {
            parts.append("focus \(focus.focusMinutes)/\(focus.restMinutes)")
            if let every = focus.breakEverySprints, let minutes = focus.breakMinutes {
                parts.append("break \(every)×\(minutes)m")
            }
        }
        if let location, !location.isEmpty { parts.append(location) }
        return parts.joined(separator: " · ")
    }

    private func kindLabel(_ kind: String) -> String {
        switch kind {
        case "activity": "ToDo"
        case "plan": "Plan"
        case "calendar": "Calendar"
        case "focus": "Focus"
        case "rest": "Rest"
        case "break": "Break"
        default: kind.capitalized
        }
    }

    private func dayItemSubtitle(_ item: DayItem) -> String {
        var parts = [kindLabel(item.kind)]
        if item.kind == "calendar", item.time == nil { parts.append("All day") }
        if let time = item.time, !time.isEmpty { parts.append(time) }
        if let minutes = item.durationMinutes { parts.append("\(minutes)m") }
        if let location = item.location, !location.isEmpty { parts.append(location) }
        if item.kind == "calendar", let name = calendar.events.first(where: { $0.id == item.id })?.calendarName, !name.isEmpty {
            parts.append(name)
        }
        return parts.joined(separator: " · ")
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(TypeScale.body)
            .foregroundStyle(Theme.muted)
            .padding(20)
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
