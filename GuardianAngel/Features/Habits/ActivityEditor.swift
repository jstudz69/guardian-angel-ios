import SwiftUI

struct ActivityEditor: View {
    var existing: ActivityItem?
    var defaultBucket: String
    var defaultDue: String
    var goals: [Goal]
    var onSave: (ActivityItem) -> Void
    var onDelete: ((ActivityItem) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var note: String
    @State private var pattern: RepeatPattern
    @State private var weekdays: Set<Int>
    @State private var dueDate: String
    @State private var time: String
    @State private var period: DayPeriod
    @State private var duration: String
    @State private var location: String
    @State private var bucket: String
    @State private var priority: TaskPriority
    @State private var reminder: String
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

    private static let reminders = ["on time", "5 min before", "15 min before", "30 min before", "1 hour before", "none"]

    init(
        existing: ActivityItem?,
        defaultBucket: String = "someday",
        defaultDue: String = dateKey(),
        goals: [Goal] = [],
        onSave: @escaping (ActivityItem) -> Void,
        onDelete: ((ActivityItem) -> Void)? = nil
    ) {
        self.existing = existing
        self.defaultBucket = defaultBucket
        self.defaultDue = defaultDue
        self.goals = goals
        self.onSave = onSave
        self.onDelete = onDelete
        let item = existing
        let focus = item?.focusSettings
        _title = State(initialValue: item?.title ?? "")
        _note = State(initialValue: item?.userNote ?? "")
        _pattern = State(initialValue: item?.repeat ?? .none)
        _weekdays = State(initialValue: Set(item?.repeatWeekdays ?? []))
        _dueDate = State(initialValue: item?.dueDate ?? "")
        _time = State(initialValue: item?.time ?? "")
        _period = State(initialValue: item?.resolvedPeriod ?? .anytime)
        _duration = State(initialValue: formatDurationMinutes(item?.durationMinutes))
        _location = State(initialValue: item?.location ?? "")
        _bucket = State(initialValue: item?.bucket ?? defaultBucket)
        _priority = State(initialValue: item?.priority ?? .medium)
        _reminder = State(initialValue: item?.reminder ?? "on time")
        _subtasks = State(initialValue: item?.subtasks ?? [])
        _tags = State(initialValue: item?.tags ?? [])
        _goalId = State(initialValue: item?.goalId)
        _optimizeFocus = State(initialValue: focus != nil)
        _scheduleBreak = State(initialValue: focus?.breakEverySprints != nil)
        _breakAfterSprints = State(initialValue: focus?.breakEverySprints.map(String.init) ?? "4")
        _breakMinutes = State(initialValue: focus?.breakMinutes.map(String.init) ?? "15")
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && !(pattern == .custom && weekdays.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    NightKicker(text: "Activities", color: Theme.lime)
                    Text(existing == nil ? "Add New Activity" : (title.isEmpty ? "Activity" : title))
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
                    NightField(title: "Enter activity", text: $title)
                    TextField("Enter note", text: $note, axis: .vertical)
                        .lineLimit(3 ... 6)
                        .padding(14)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                        .tint(Theme.lime)

                    fieldLabel("Bucket")
                    wrapChips([("someday", "Someday"), ("scheduled", "Scheduled")], selected: bucket) { bucket = $0 }

                    fieldLabel("Repeat")
                    wrapChips(RepeatPattern.allCases.map { ($0, repeatChipLabel($0)) }, selected: pattern) { pattern = $0 }
                    if pattern == .custom {
                        NightWeekdays(selected: $weekdays)
                    }

                    fieldLabel("Due date")
                    HStack(spacing: 8) {
                        NightChip(label: "None", on: dueDate.isEmpty) { dueDate = "" }
                        NightChip(label: "Today", on: dueDate == defaultDue) { dueDate = defaultDue }
                    }
                    NightField(title: "Due YYYY-MM-DD", text: $dueDate, keyboard: .numbersAndPunctuation)

                    fieldLabel("Time")
                    wrapChips(DayPeriod.allCases.map { ($0, $0.label) }, selected: time.count >= 4 ? nil : period) { next in
                        period = next
                        time = ""
                    }
                    NightChip(label: "Specific time", on: time.count >= 4) {
                        if time.count < 4 { time = "09:00" }
                    }
                    NightField(title: "Time HH:MM", text: $time, keyboard: .numbersAndPunctuation)
                    NightField(title: "Duration (15m, 1h 30m)", text: $duration)
                    NightField(title: "Location (optional)", text: $location)

                    NightChip(label: "Optimize for focus", on: optimizeFocus) {
                        optimizeFocus.toggle()
                        if !optimizeFocus { scheduleBreak = false }
                    }
                    if optimizeFocus {
                        Text("25m focus · 5m rest, skips meetings. Duration is the full work window.")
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

                    section("Details")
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

                    fieldLabel("Priority")
                    wrapChips(TaskPriority.allCases.map { ($0, $0.label) }, selected: priority) { priority = $0 }

                    fieldLabel("Reminder")
                    wrapChips(Self.reminders.map { ($0, $0) }, selected: reminder) { reminder = $0 }

                    if !goals.isEmpty {
                        fieldLabel("Linked goal")
                        wrapChips(
                            ([("", "None")] + goals.prefix(8).map { ($0.id, $0.title) }),
                            selected: goalId ?? ""
                        ) { goalId = $0.isEmpty ? nil : $0 }
                    }

                    NightAction(label: existing == nil ? "Create activity" : "Save activity", enabled: canSave, action: save)
                    if existing != nil {
                        Button("Delete activity") { confirmDelete = true }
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
        .confirmationDialog("Delete this activity?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete activity", role: .destructive) {
                if let existing { onDelete?(existing); dismiss() }
            }
            Button("Cancel", role: .cancel) {}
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
        let value = subtaskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        subtasks.append(Subtask(id: newId(), title: value, done: false))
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
        let trimmedTime = time.trimmingCharacters(in: .whitespaces)
        let specific = trimmedTime.count >= 4
        let due = dueDate.trimmingCharacters(in: .whitespaces)
        var settings: FocusSettings?
        if optimizeFocus {
            settings = FocusSettings.pomodoro
            if scheduleBreak {
                settings?.breakEverySprints = max(1, Int(breakAfterSprints) ?? 4)
                settings?.breakMinutes = max(5, Int(breakMinutes) ?? 15)
            }
        }
        let weekdayList = pattern == .custom ? weekdays.sorted() : []
        let resolvedBucket: String = {
            if bucket == "someday" && pattern == .none && due.isEmpty { return "someday" }
            if pattern != .none || !due.isEmpty { return "scheduled" }
            return bucket
        }()
        let activity = ActivityItem(
            id: existing?.id ?? newId(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            note: FocusSettings.embed(settings, into: note),
            dueDate: due.isEmpty ? nil : String(due.prefix(10)),
            repeat: pattern,
            repeatWeekday: pattern == .weekly
                ? (existing?.repeatWeekday ?? weekday(of: defaultDue))
                : (pattern == .custom ? weekdayList.first : nil),
            repeatWeekdays: weekdayList,
            time: specific ? trimmedTime : nil,
            durationMinutes: parseDurationInput(duration) ?? (optimizeFocus ? FocusEngine.defaultWindowMinutes : nil),
            period: specific ? periodFromFields(time: trimmedTime, period: nil).rawValue : period.rawValue,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : location.trimmingCharacters(in: .whitespacesAndNewlines),
            bucket: resolvedBucket,
            createdAt: existing?.createdAt ?? ISO8601DateFormatter().string(from: Date()),
            timesPerDay: existing?.timesPerDay,
            reminder: reminder,
            subtasks: subtasks,
            tags: tags,
            priority: priority,
            goalId: goalId
        )
        onSave(activity)
        dismiss()
    }
}
