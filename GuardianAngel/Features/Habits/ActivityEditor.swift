import SwiftUI

struct ActivityEditor: View {
    var existing: ActivityItem?
    var defaultBucket: String
    var defaultDue: String
    var goals: [Goal]
    var onSave: (ActivityItem) -> Void
    var onDelete: ((ActivityItem) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppDataStore.self) private var store
    @State private var title: String
    @State private var note: String
    @State private var pattern: RepeatPattern
    @State private var weekdays: Set<Int>
    @State private var hasDueDate: Bool
    @State private var dueDateValue: Date
    @State private var usesSpecificTime: Bool
    @State private var timeDate: Date
    @State private var showTimePicker: Bool
    @State private var period: DayPeriod
    @State private var durationMinutes: Int
    @State private var showDurationPicker: Bool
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
    @State private var stake: StakeDraft
    @State private var usageDraft: ForegroundUsageDraft
    @State private var verification: VerificationDraft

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
        _hasDueDate = State(initialValue: item?.dueDate != nil && !(item?.dueDate ?? "").isEmpty)
        _dueDateValue = State(initialValue: parseDateKey(item?.dueDate) ?? Date())
        let specific = (item?.time ?? "").count >= 4
        _usesSpecificTime = State(initialValue: specific)
        _timeDate = State(initialValue: Self.date(from: item?.time) ?? Self.defaultTime)
        _showTimePicker = State(initialValue: false)
        _period = State(initialValue: item?.resolvedPeriod ?? .anytime)
        _durationMinutes = State(initialValue: item?.durationMinutes ?? 30)
        _showDurationPicker = State(initialValue: false)
        _location = State(initialValue: item?.location ?? "")
        _bucket = State(initialValue: item?.bucket ?? defaultBucket)
        _priority = State(initialValue: item?.priority ?? .medium)
        _reminder = State(initialValue: item?.reminder ?? "on time")
        _subtasks = State(initialValue: item?.subtasks ?? [])
        _tags = State(initialValue: item?.tags ?? [])
        _goalId = State(initialValue: item?.goalId)
        _optimizeFocus = State(initialValue: focus != nil)
        _stake = State(initialValue: StakeDraft.from(item?.stake, around: item?.time))
        _usageDraft = State(initialValue: AppUsageStore.draft(id: item?.id, proof: item?.verification, fallbackMinutes: item?.durationMinutes))
        _verification = State(initialValue: VerificationDraft.from(item?.verification, around: item?.time, address: item?.location, duration: item?.durationMinutes))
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
                    NightKicker(text: "New routine // habit protocol", color: Theme.lime)
                    Text(existing == nil ? "Create Activity" : (title.isEmpty ? "Activity" : title))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                Spacer()
                Button("CLOSE") { dismiss() }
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
                    ProtocolSection(title: "01  //  Protocol definition", trailing: "Req-01", trailingColor: Theme.lime) {
                        Text("Activity title")
                            .font(TypeScale.labelMd)
                            .tracking(1.3)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.muted)
                        TextField("Deep Work / System Architecture", text: $title)
                            .font(TypeScale.headlineSm)
                            .padding(12)
                            .background(Color(red: 13 / 255, green: 15 / 255, blue: 12 / 255))
                            .foregroundStyle(Theme.text)
                            .tint(Theme.lime)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        TextField("Note", text: $note, axis: .vertical)
                            .lineLimit(2 ... 4)
                            .font(TypeScale.body)
                            .padding(12)
                            .background(Theme.fill)
                            .foregroundStyle(Theme.text)
                            .tint(Theme.lime)
                    }
                    ProtocolSection(title: "02  //  Temporal windows", trailing: "Chrono-lock", trailingColor: Theme.amber) {
                    fieldLabel("Time")
                    wrapChips(DayPeriod.allCases.map { ($0, $0.label) }, selected: usesSpecificTime ? nil : period) { next in
                        period = next
                        usesSpecificTime = false
                        showTimePicker = false
                    }
                    NightChip(label: "Specific time", on: usesSpecificTime) {
                        usesSpecificTime.toggle()
                        if usesSpecificTime { showTimePicker = true }
                    }
                    if usesSpecificTime {
                        HStack {
                            Text(clockText)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Button(showTimePicker ? "Done" : "Change") { showTimePicker.toggle() }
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
                    }
                    ProtocolSection(title: "03  //  Cycle cadence", trailing: pattern.rawValue) {
                    fieldLabel("Bucket")
                    wrapChips([("someday", "Someday"), ("scheduled", "Scheduled")], selected: bucket) { bucket = $0 }
                    fieldLabel("Repeat")
                    wrapChips(RepeatPattern.allCases.map { ($0, repeatChipLabel($0)) }, selected: pattern) { pattern = $0 }
                    if pattern == .custom || pattern == .weekly {
                        NightWeekdays(selected: $weekdays)
                    }
                    fieldLabel("Due date")
                    NightDateField(title: "Due date", date: $dueDateValue, enabled: $hasDueDate)
                    AddressField(title: "Location (optional)", text: $location)
                    }
                    ProtocolSection(
                        title: "Verification // Conditions",
                        trailing: verificationLabel,
                        trailingColor: verificationLabel == "Off" ? Theme.muted : Theme.lime
                    ) {
                        VerificationSection(
                            draft: $verification,
                            usage: $usageDraft,
                            itemId: existing?.id,
                            kind: "activity"
                        )
                    }
                    ProtocolSection(title: "Stake  //  Escrow", trailing: stake.enabled ? stakeMoney(stake.cents) : "Off", trailingColor: stake.enabled ? Theme.coral : Theme.muted) {
                    stakeSection
                    }
                    ProtocolSection(title: "04  //  Payload", trailing: "Optional", startsOpen: false) {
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
                    }

                    NightAction(label: existing == nil ? "Save activity protocol" : "Save activity protocol", enabled: canSave, action: save)
                    if existing != nil {
                        if existing?.stake?.isLocked() == true {
                            Text(existing?.stake?.lockLabel ?? "Locked")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.amber)
                                .frame(maxWidth: .infinity)
                        } else {
                            Button("Delete activity") { confirmDelete = true }
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.coral)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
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
        .confirmationDialog("Delete this activity?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete activity", role: .destructive) {
                if let existing { onDelete?(existing); dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private static let durationPresets = [5, 10, 15, 20, 25, 30, 45, 60, 90, 120]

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

    private var verificationLabel: String {
        var parts: [String] = []
        if verification.locationOn { parts.append("Place") }
        if usageDraft.enabled { parts.append("\(usageDraft.minutes) min") }
        return parts.isEmpty ? "Off" : parts.joined(separator: " · ")
    }

    private var stakeDueToday: Bool {
        guard let existingStake = existing?.stake else { return true }
        let weekdayList = pattern == .custom ? weekdays.sorted() : []
        return stakeIsDue(
            on: dateKey(),
            startsOn: existingStake.startsOn,
            pattern: pattern,
            weekdayTarget: pattern == .weekly ? existing?.repeatWeekday : nil,
            weekdays: weekdayList,
            dueDate: hasDueDate ? dateKey(dueDateValue) : existing?.dueDate
        )
    }

    private var stakeSection: some View {
        StakeEditorSection(
            noun: "activity",
            kind: "activity",
            refId: existing?.id,
            draft: $stake,
            existing: existing?.stake,
            missedCents: existing.map { store.missedStakeCents(kind: "activity", refId: $0.id) } ?? 0,
            unpaidCents: store.unpaidStakeCents,
            dueChargeCents: store.dueStakeChargeCents,
            respectsSchedule: true,
            dueToday: stakeDueToday
        )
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
        Task { await commit() }
    }

    private func commit() async {
        guard canSave else { return }
        var draft = stake
        await draft.resolvePlace()
        let activityId = existing?.id ?? newId()
        var proofDraft = verification
        await proofDraft.resolvePlace()
        let countedMinutes = AppUsageStore.shared.apply(draft: usageDraft, habitId: activityId)
        let proof = proofDraft.saved(appOn: usageDraft.enabled && countedMinutes != nil, appMinutes: countedMinutes ?? usageDraft.minutes)
        let trimmedTime = usesSpecificTime ? clockText : ""
        let specific = usesSpecificTime
        let due = hasDueDate ? dateKey(dueDateValue) : ""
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
        let typedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedLocation = typedLocation.isEmpty ? proof?.address : typedLocation
        let activity = ActivityItem(
            id: activityId,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            note: FocusSettings.embed(settings, into: note),
            dueDate: due.isEmpty ? nil : String(due.prefix(10)),
            repeat: pattern,
            repeatWeekday: pattern == .weekly
                ? (existing?.repeatWeekday ?? weekday(of: defaultDue))
                : (pattern == .custom ? weekdayList.first : nil),
            repeatWeekdays: weekdayList,
            time: specific ? trimmedTime : nil,
            durationMinutes: durationMinutes > 0
                ? durationMinutes
                : (optimizeFocus ? FocusEngine.defaultWindowMinutes : nil),
            period: specific ? periodFromFields(time: trimmedTime, period: nil).rawValue : period.rawValue,
            location: storedLocation,
            bucket: resolvedBucket,
            createdAt: existing?.createdAt ?? ISO8601DateFormatter().string(from: Date()),
            timesPerDay: existing?.timesPerDay,
            reminder: reminder,
            subtasks: subtasks,
            tags: tags,
            priority: priority,
            goalId: goalId,
            stake: StakeCommitment.resolved(draft: draft, existing: existing?.stake),
            verification: proof
        )
        onSave(activity)
        dismiss()
    }

    private var clockText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: timeDate)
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
