import SwiftUI

struct RoutineEditor: View {
    var existing: Habit?
    var goals: [Goal]
    var routineCounts: [String: Int]
    var onSave: (Habit) -> Void
    var onDelete: ((Habit) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var note: String
    @State private var pattern: RepeatPattern
    @State private var weekdays: Set<Int>
    @State private var usesSpecificTime: Bool
    @State private var timeDate: Date
    @State private var showTimePicker: Bool
    @State private var period: DayPeriod
    @State private var durationMinutes: Int
    @State private var showDurationPicker: Bool
    @State private var location: String
    @State private var priority: TaskPriority
    @State private var reminder: String
    @State private var timesPerDay: Int
    @State private var subtasks: [Subtask]
    @State private var tags: [String]
    @State private var goalId: String?
    @State private var subtaskDraft = ""
    @State private var tagDraft = ""
    @State private var addingTag = false
    @State private var optimizeFocus: Bool
    @State private var scheduleBreak: Bool
    @State private var breakAfterSprints: String
    @State private var breakMinutes: String
    @State private var confirmDelete = false
    @State private var detailsOpen = false

    private static let reminders = ["on time", "5 min before", "15 min before", "30 min before", "1 hour before", "none"]
    private static let durationPresets = [5, 10, 15, 20, 25, 30, 45, 60, 90, 120]

    init(existing: Habit?, goals: [Goal] = [], routineCounts: [String: Int] = [:], onSave: @escaping (Habit) -> Void, onDelete: ((Habit) -> Void)? = nil) {
        self.existing = existing
        self.goals = goals
        self.routineCounts = routineCounts
        self.onSave = onSave
        self.onDelete = onDelete
        let habit = existing
        let focus = habit?.focusSettings
        let specific = (habit?.time ?? "").count >= 4
        _name = State(initialValue: habit?.name ?? "")
        _note = State(initialValue: habit?.userNote ?? "")
        _pattern = State(initialValue: habit?.repeat ?? .daily)
        _weekdays = State(initialValue: Set(habit?.repeatWeekdays ?? []))
        _usesSpecificTime = State(initialValue: specific)
        _timeDate = State(initialValue: Self.date(from: habit?.time) ?? Self.defaultTime)
        _showTimePicker = State(initialValue: false)
        _period = State(initialValue: habit?.resolvedPeriod ?? .morning)
        _durationMinutes = State(initialValue: habit?.durationMinutes ?? 30)
        _showDurationPicker = State(initialValue: false)
        _location = State(initialValue: habit?.location ?? "")
        _priority = State(initialValue: habit?.priority ?? .medium)
        _reminder = State(initialValue: habit?.reminder ?? "on time")
        _timesPerDay = State(initialValue: max(1, habit?.timesPerDay ?? 1))
        _subtasks = State(initialValue: habit?.subtasks ?? [])
        _tags = State(initialValue: habit?.tags ?? [])
        _goalId = State(initialValue: habit?.goalId)
        _optimizeFocus = State(initialValue: focus != nil)
        _scheduleBreak = State(initialValue: focus?.breakEverySprints != nil)
        _breakAfterSprints = State(initialValue: focus?.breakEverySprints.map(String.init) ?? "4")
        _breakMinutes = State(initialValue: focus?.breakMinutes.map(String.init) ?? "15")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !(pattern == .custom && weekdays.isEmpty)
    }

    private var clockText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: timeDate)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    NightKicker(text: "Routines", color: Theme.lime)
                    Text(existing == nil ? "Add New Routine" : (name.isEmpty ? "Routine" : name))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                Spacer()
                Button("CANCEL") { dismiss() }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.muted)
                    .padding(.trailing, 8)
                Button("SAVE") { save() }
                    .font(TypeScale.kicker)
                    .foregroundStyle(canSave ? Theme.bg : Theme.quiet)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(canSave ? Theme.lime : Theme.fill)
                    .disabled(!canSave)
            }
            .padding(16)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    NightField(title: "Enter routine", text: $name)
                    TextField("Enter note", text: $note, axis: .vertical)
                        .lineLimit(3 ... 6)
                        .padding(14)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                        .tint(Theme.lime)

                    fieldLabel("Repeat")
                    wrapChips(RepeatPattern.allCases.map { item in
                        (item, repeatChipLabel(item))
                    }, selected: pattern) { pattern = $0 }

                    if pattern == .custom {
                        NightWeekdays(selected: $weekdays)
                    }

                    fieldLabel("Time")
                    wrapChips(DayPeriod.allCases.map { ($0, $0.label) }, selected: usesSpecificTime ? nil : period) { next in
                        period = next
                        usesSpecificTime = false
                        showTimePicker = false
                    }
                    NightChip(label: "Specific time", on: usesSpecificTime) {
                        usesSpecificTime.toggle()
                        if usesSpecificTime {
                            showTimePicker = true
                        } else {
                            showTimePicker = false
                        }
                    }
                    if usesSpecificTime {
                        HStack {
                            Text(clockText)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Button(showTimePicker ? "Done" : "Change") {
                                showTimePicker.toggle()
                            }
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.lime)
                        }
                        .padding(12)
                        .background(Theme.fill)
                        if showTimePicker {
                            DatePicker("Time", selection: $timeDate, displayedComponents: .hourAndMinute)
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .colorScheme(.dark)
                                .tint(Theme.lime)
                        }
                    }

                    fieldLabel("Duration")
                    Button {
                        showDurationPicker = true
                    } label: {
                        HStack {
                            Text(durationMinutes > 0 ? formatDurationMinutes(durationMinutes) : "Choose duration")
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text("Select")
                                .font(TypeScale.kicker)
                                .foregroundStyle(Theme.lime)
                        }
                        .padding(14)
                        .background(Theme.fill)
                    }
                    .buttonStyle(.plain)
                    AddressField(title: "Location (optional)", text: $location)

                    fieldLabel("Linked goal")
                    Menu {
                        Button("None") { goalId = nil }
                        ForEach(goals) { goal in
                            Button(goal.title) { goalId = goal.id }
                        }
                    } label: {
                        HStack {
                            Text("Linked to goal")
                                .foregroundStyle(Theme.muted)
                            Spacer()
                            Text(goals.first { $0.id == goalId }?.title ?? "None")
                                .foregroundStyle(Theme.lime)
                                .lineLimit(1)
                        }
                        .padding(12)
                        .background(Theme.fill)
                    }
                    if let goalId {
                        let attached = max(0, (routineCounts[goalId] ?? 0) - (existing?.goalId == goalId ? 1 : 0))
                        if attached >= 2 {
                            Text(attached >= 4
                                 ? "This goal already has \(attached) routines. Linking another may over-schedule the week."
                                 : "This goal already has \(attached) routine\(attached == 1 ? "" : "s") attached.")
                                .font(.system(size: 12))
                                .foregroundStyle(attached >= 4 ? Theme.coral : Theme.amber)
                        }
                    }

                    NightChip(label: "Optimize for focus", on: optimizeFocus) {
                        optimizeFocus.toggle()
                        if !optimizeFocus { scheduleBreak = false }
                    }
                    if optimizeFocus {
                        Text("25m focus · 5m rest, skips meetings and scheduled rest. Duration is the full work window.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                        NightChip(label: "Schedule break", on: scheduleBreak) { scheduleBreak.toggle() }
                        if scheduleBreak {
                            HStack(spacing: 8) {
                                NightField(title: "Sprints before break", text: $breakAfterSprints, keyboard: .numberPad)
                                NightField(title: "Break minutes", text: $breakMinutes, keyboard: .numberPad)
                            }
                        }
                    }

                    section("Subtasks")
                    ForEach(subtasks) { item in
                        HStack {
                            Text(item.title)
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Button {
                                subtasks.removeAll { $0.id == item.id }
                            } label: {
                                Text("×").foregroundStyle(Theme.faint).font(.system(size: 18))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(Theme.fill)
                    }
                    HStack(spacing: 8) {
                        NightField(title: "Enter subtask", text: $subtaskDraft)
                        Button {
                            addSubtask()
                        } label: {
                            Text("+")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(Theme.bg)
                                .frame(width: 40, height: 40)
                                .background(subtaskDraft.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.fill : Theme.lime)
                        }
                        .buttonStyle(.plain)
                        .disabled(subtaskDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    DisclosureGroup(isExpanded: $detailsOpen) {
                        VStack(alignment: .leading, spacing: 12) {
                            dropdown("Priority", priority.label) {
                                ForEach(TaskPriority.allCases) { item in
                                    Button(item.label) { priority = item }
                                }
                            }
                            dropdown("Times per day", "\(timesPerDay)×") {
                                ForEach([1, 2, 3, 4], id: \.self) { item in
                                    Button("\(item)×") { timesPerDay = item }
                                }
                            }
                            dropdown("Reminder", reminder) {
                                ForEach(Self.reminders, id: \.self) { item in
                                    Button(item) { reminder = item }
                                }
                            }
                            HStack {
                                Text("Tags").foregroundStyle(Theme.text)
                                Spacer()
                                ForEach(tags, id: \.self) { tag in
                                    Button {
                                        tags.removeAll { $0 == tag }
                                    } label: {
                                        Text(tag)
                                            .font(TypeScale.kicker)
                                            .foregroundStyle(Theme.bg)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Theme.lime)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if addingTag {
                                    TextField("tag", text: $tagDraft)
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.text)
                                        .frame(width: 72)
                                        .onSubmit { addTag() }
                                } else {
                                    Button("+ add") { addingTag = true }
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                            .padding(12)
                            .background(Theme.fill)
                        }
                        .padding(.top, 10)
                    } label: {
                        NightKicker(text: "Details", color: Theme.faint)
                    }
                    .tint(Theme.lime)
                    .padding(.top, 8)

                    NightAction(label: existing == nil ? "Create routine" : "Save routine", enabled: canSave, action: save)
                    if existing != nil {
                        Button("Delete routine") { confirmDelete = true }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.coral)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }
                .padding(16)
                .padding(.bottom, 40)
            }
        }
        .background(Theme.bg)
        .sheet(isPresented: $showDurationPicker) {
            durationSheet
                .presentationDetents([.medium])
                .preferredColorScheme(.dark)
        }
        .confirmationDialog("Delete this routine from every day?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete routine", role: .destructive) {
                if let existing { onDelete?(existing); dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var durationSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            NightKicker(text: "Duration")
            Text(formatDurationMinutes(durationMinutes))
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.text)
            HStack {
                Picker("Hours", selection: hoursBinding) {
                    ForEach(0 ..< 6, id: \.self) { hour in
                        Text("\(hour)h").tag(hour)
                    }
                }
                .pickerStyle(.wheel)
                Picker("Minutes", selection: minutesBinding) {
                    ForEach([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55], id: \.self) { minute in
                        Text("\(minute)m").tag(minute)
                    }
                }
                .pickerStyle(.wheel)
            }
            .frame(height: 140)
            NightChipRow(items: Self.durationPresets.map { ($0, formatDurationMinutes($0)) }, selected: durationMinutes) { durationMinutes = $0 }
            NightAction(label: "Done") { showDurationPicker = false }
        }
        .padding(24)
        .background(Theme.bg)
    }

    private var hoursBinding: Binding<Int> {
        Binding(
            get: { durationMinutes / 60 },
            set: { durationMinutes = max(5, $0 * 60 + durationMinutes % 60) }
        )
    }

    private var minutesBinding: Binding<Int> {
        Binding(
            get: { durationMinutes % 60 },
            set: { durationMinutes = max(5, (durationMinutes / 60) * 60 + $0) }
        )
    }

    private func dropdown<Content: View>(_ title: String, _ value: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            HStack {
                Text(title).foregroundStyle(Theme.muted)
                Spacer()
                Text(value).foregroundStyle(Theme.lime)
            }
            .padding(12)
            .background(Theme.fill)
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        NightKicker(text: text, color: Theme.faint)
            .padding(.top, 4)
    }

    private func section(_ title: String) -> some View {
        HStack {
            NightKicker(text: title, color: Theme.faint)
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
        .padding(.top, 8)
    }

    private func wrapChips<T: Hashable>(_ items: [(T, String)], selected: T?, onSelect: @escaping (T) -> Void) -> some View {
        NightChipRow(items: items, selected: selected, onSelect: onSelect)
    }

    private func repeatChipLabel(_ pattern: RepeatPattern) -> String {
        switch pattern {
        case .none: "One time"
        case .daily: "Every day"
        case .weekdays: "Weekdays"
        case .weekly: "Weekly"
        case .custom: "Select days"
        }
    }

    private func addSubtask() {
        let title = subtaskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        subtasks.append(Subtask(id: newId(), title: title, done: false))
        subtaskDraft = ""
    }

    private func addTag() {
        let tag = tagDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tag.isEmpty, !tags.contains(tag) { tags.append(tag) }
        tagDraft = ""
        addingTag = false
    }

    private func save() {
        guard canSave else { return }
        var settings: FocusSettings?
        if optimizeFocus {
            settings = FocusSettings.pomodoro
            if scheduleBreak {
                settings?.breakEverySprints = max(1, Int(breakAfterSprints) ?? 4)
                settings?.breakMinutes = max(5, Int(breakMinutes) ?? 15)
            }
        }
        let weekdayList = pattern == .custom ? weekdays.sorted() : []
        let specific = usesSpecificTime
        let habit = Habit(
            id: existing?.id ?? newId(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            type: .positive,
            note: FocusSettings.embed(settings, into: note),
            repeat: pattern,
            repeatWeekday: pattern == .weekly ? (existing?.repeatWeekday ?? weekday(of: dateKey())) : (pattern == .custom ? weekdayList.first : nil),
            repeatWeekdays: weekdayList,
            time: specific ? clockText : nil,
            durationMinutes: durationMinutes > 0 ? durationMinutes : (optimizeFocus ? FocusEngine.defaultWindowMinutes : nil),
            period: specific ? periodFromFields(time: clockText, period: nil).rawValue : period.rawValue,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : location.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: existing?.createdAt ?? ISO8601DateFormatter().string(from: Date()),
            targetMinutesPerDay: existing?.targetMinutesPerDay,
            timesPerDay: timesPerDay,
            reminder: reminder,
            subtasks: subtasks,
            tags: tags,
            priority: priority,
            goalId: goalId
        )
        onSave(habit)
        dismiss()
    }

    private static var defaultTime: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    }

    private static func date(from clock: String?) -> Date? {
        guard let clock, clock.count >= 4 else { return nil }
        let parts = clock.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())
    }
}
