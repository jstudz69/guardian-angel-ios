import SwiftUI

struct RoutineEditor: View {
    var existing: Habit?
    var goals: [Goal]
    var routineCounts: [String: Int]
    var onSave: (Habit) -> Void
    var onDelete: ((Habit) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppDataStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @State private var name: String
    @State private var note: String
    @State private var pattern: RepeatPattern
    @State private var weekdays: Set<Int>
    @State private var repeatOn: Bool
    @State private var timeDate: Date
    @State private var showTimePicker: Bool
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
    @State private var pillar: HabitPillar
    @State private var calendarBlock: Bool
    @State private var stake: StakeDraft
    @State private var usageDraft: ForegroundUsageDraft
    @State private var verification: VerificationDraft

    private static let reminders = ["on time", "5 min before", "15 min before", "30 min before", "1 hour before", "none"]
    private static let durationPresets = [15, 30, 45, 60, 90]

    init(existing: Habit?, goals: [Goal] = [], routineCounts: [String: Int] = [:], onSave: @escaping (Habit) -> Void, onDelete: ((Habit) -> Void)? = nil) {
        self.existing = existing
        self.goals = goals
        self.routineCounts = routineCounts
        self.onSave = onSave
        self.onDelete = onDelete
        let habit = existing
        let focus = habit?.focusSettings
        let storedDays = Set(habit?.repeatWeekdays ?? [])
        _name = State(initialValue: habit?.name ?? "")
        _note = State(initialValue: habit?.userNote ?? "")
        _pattern = State(initialValue: habit?.repeat ?? .weekdays)
        _weekdays = State(initialValue: Self.initialDays(pattern: habit?.repeat ?? .weekdays, stored: storedDays, weekday: habit?.repeatWeekday))
        _repeatOn = State(initialValue: (habit?.repeat ?? .weekdays) != .none)
        _timeDate = State(initialValue: Self.date(from: habit?.time) ?? Self.defaultTime)
        _showTimePicker = State(initialValue: false)
        _durationMinutes = State(initialValue: habit?.durationMinutes ?? 90)
        _showDurationPicker = State(initialValue: false)
        _location = State(initialValue: habit?.location ?? "")
        _priority = State(initialValue: habit?.priority ?? .medium)
        _reminder = State(initialValue: habit?.reminder ?? "on time")
        _timesPerDay = State(initialValue: max(1, habit?.timesPerDay ?? 1))
        _subtasks = State(initialValue: habit?.subtasks ?? [])
        _tags = State(initialValue: (habit?.tags ?? []).filter { HabitPillar(rawValue: $0) == nil && $0 != "calendar-block" })
        _goalId = State(initialValue: habit?.goalId)
        _optimizeFocus = State(initialValue: focus != nil)
        _scheduleBreak = State(initialValue: focus?.breakEverySprints != nil)
        _breakAfterSprints = State(initialValue: focus?.breakEverySprints.map(String.init) ?? "4")
        _breakMinutes = State(initialValue: focus?.breakMinutes.map(String.init) ?? "15")
        _pillar = State(initialValue: HabitPillar.from(tags: habit?.tags ?? []))
        _calendarBlock = State(initialValue: habit?.tags.contains("calendar-block") == true)
        _stake = State(initialValue: StakeDraft.from(habit?.stake, around: habit?.time))
        _usageDraft = State(initialValue: AppUsageStore.draft(for: habit))
        _verification = State(initialValue: VerificationDraft.from(habit?.verification, around: habit?.time, address: habit?.location, duration: habit?.durationMinutes))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !(repeatOn && weekdays.isEmpty)
    }

    private var clockText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: timeDate)
    }

    private var clockFace: (digits: String, meridiem: String) {
        let digits = DateFormatter()
        digits.dateFormat = "h:mm"
        let meridiem = DateFormatter()
        meridiem.dateFormat = "a"
        return (digits.string(from: timeDate), meridiem.string(from: timeDate))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.lime).frame(width: 6, height: 6)
                        Text("New routine // habit protocol")
                            .font(TypeScale.kicker)
                            .tracking(1.8)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.lime)
                    }
                    Text(existing == nil ? "Create Habit" : (name.isEmpty ? "Habit" : name))
                        .font(TypeScale.title)
                        .tracking(-0.3)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .font(TypeScale.labelMd)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(Theme.lime)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Telemetry slot")
                                .font(TypeScale.kicker)
                                .tracking(1.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.muted)
                            Text("Protocol config & staking")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.text)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .instrumentCard()

                    ProtocolSection(title: "01  //  Protocol definition", trailing: "Req-01", trailingColor: Theme.lime) {
                        labeled("Activity title")
                        HStack {
                            TextField("Deep Work / System Architecture", text: $name)
                                .font(TypeScale.headlineSm)
                                .foregroundStyle(Theme.text)
                                .tint(Theme.lime)
                            Image(systemName: "terminal")
                                .foregroundStyle(Theme.lime)
                        }
                        .padding(12)
                        .background(Color(red: 13 / 255, green: 15 / 255, blue: 12 / 255))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        labeled("Pillar category")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(HabitPillar.allCases) { item in
                                    let on = pillar == item
                                    Button { pillar = item } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: item.symbol)
                                                .font(.system(size: 11, weight: .semibold))
                                            Text(item.label)
                                                .font(TypeScale.labelMd)
                                                .tracking(0.8)
                                                .textCase(.uppercase)
                                        }
                                        .foregroundStyle(on ? Theme.bg : Theme.muted)
                                        .padding(.horizontal, 10)
                                        .frame(height: 28)
                                        .background(on ? Theme.lime : Theme.fill)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    ProtocolSection(title: "02  //  Temporal windows", trailing: "Chrono-lock", trailingColor: Theme.amber) {
                        HStack(spacing: 8) {
                            Button { showTimePicker.toggle() } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Start execution")
                                        .font(TypeScale.kicker)
                                        .tracking(1.4)
                                        .textCase(.uppercase)
                                        .foregroundStyle(Theme.muted)
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Text(clockFace.digits)
                                            .font(TypeScale.display)
                                            .foregroundStyle(Theme.text)
                                        Text(clockFace.meridiem)
                                            .font(TypeScale.labelMd)
                                            .textCase(.uppercase)
                                            .foregroundStyle(Theme.lime)
                                    }
                                    Text("Local system time")
                                        .font(TypeScale.bodySm)
                                        .foregroundStyle(Theme.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(Color(red: 13 / 255, green: 15 / 255, blue: 12 / 255))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            Button { showDurationPicker = true } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Allotted window")
                                        .font(TypeScale.kicker)
                                        .tracking(1.4)
                                        .textCase(.uppercase)
                                        .foregroundStyle(Theme.muted)
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Text("\(durationMinutes)")
                                            .font(TypeScale.display)
                                            .foregroundStyle(Theme.lime)
                                        Text("min")
                                            .font(TypeScale.labelMd)
                                            .textCase(.uppercase)
                                            .foregroundStyle(Theme.muted)
                                    }
                                    Text(durationMinutes >= 60 ? "High cadence" : "Short block")
                                        .font(TypeScale.bodySm)
                                        .foregroundStyle(Theme.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(Color(red: 13 / 255, green: 15 / 255, blue: 12 / 255))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                        if showTimePicker {
                            DatePicker("Time", selection: $timeDate, displayedComponents: .hourAndMinute)
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .colorScheme(.dark)
                                .tint(Theme.lime)
                        }
                        labeled("Duration presets")
                        HStack(spacing: 6) {
                            ForEach(Self.durationPresets, id: \.self) { minutes in
                                let on = durationMinutes == minutes
                                Button { durationMinutes = minutes } label: {
                                    Text("\(minutes)m")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(on ? Theme.bg : Theme.muted)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(on ? Theme.lime : Theme.fill)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack(spacing: 10) {
                            Image(systemName: "sun.max")
                                .foregroundStyle(Theme.amber)
                                .frame(width: 32, height: 32)
                                .background(Theme.fill)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Assigned allocation")
                                    .font(TypeScale.kicker)
                                    .tracking(1.2)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Theme.muted)
                                Text(allocationLabel)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("Optimal")
                                .font(TypeScale.kicker)
                                .tracking(1.0)
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.lime)
                        }
                        .padding(12)
                        .background(Theme.bg.opacity(0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    ProtocolSection(
                        title: "03  //  Cycle cadence",
                        trailing: repeatOn ? "\(weekdays.count) days" : "Once",
                        trailingColor: Theme.lime
                    ) {
                        HStack {
                            labeled("Execution days")
                            Spacer()
                            Text(repeatOn ? "\(weekdays.count) days selected" : "Not repeating")
                                .font(TypeScale.kicker)
                                .tracking(1.0)
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.lime)
                        }
                        NightWeekdays(selected: $weekdays)
                        InstrumentToggle(
                            title: "Repeat weekly",
                            detail: "Continuous recurrence on the selected days",
                            systemImage: "repeat",
                            isOn: $repeatOn
                        )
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
                            kind: "routine"
                        )
                    }

                    ProtocolSection(title: "04  //  Defense & sync", trailing: stake.enabled ? "Armed" : "Open", trailingColor: stake.enabled ? Theme.lime : Theme.muted) {
                        InstrumentToggle(
                            title: "Calendar hard block",
                            detail: calendar.isConnected
                                ? "Saved on this habit. Day planning still reads \(calendar.writeCalendar?.summary ?? "Google Calendar"), it does not punch a hard block from this switch."
                                : "Saved on this habit. Connect Google Calendar in Profile before a block can be written.",
                            systemImage: "calendar",
                            isOn: $calendarBlock
                        )
                        InstrumentToggle(
                            title: "Strict guardian protocol",
                            detail: "Turns the stake lock on. The health target below is what the stake measures. Location and app time in Verification check the day off.",
                            systemImage: "checkmark.shield",
                            tint: Theme.amber,
                            isOn: $stake.enabled
                        )
                    }

                    ProtocolSection(title: "Stake  //  Escrow", trailing: stake.enabled ? stakeMoney(stake.cents) : "Off", trailingColor: Theme.coral) {
                        StakeEditorSection(
                            noun: "habit",
                            kind: "routine",
                            refId: existing?.id,
                            draft: $stake,
                            existing: existing?.stake,
                            missedCents: existing.map { store.missedStakeCents(kind: "routine", refId: $0.id) } ?? 0,
                            unpaidCents: store.unpaidStakeCents,
                            dueChargeCents: store.dueStakeChargeCents,
                            respectsSchedule: true,
                            dueToday: stakeDueToday
                        )
                    }

                    ProtocolSection(title: "05  //  Payload", trailing: "Optional", startsOpen: false) {
                        TextField("Note", text: $note, axis: .vertical)
                            .lineLimit(3 ... 6)
                            .font(TypeScale.body)
                            .padding(12)
                            .background(Theme.fill)
                            .foregroundStyle(Theme.text)
                            .tint(Theme.lime)
                        AddressField(title: "Location (optional)", text: $location)
                        goalMenu
                        InstrumentToggle(
                            title: "Optimize for focus",
                            detail: "25m focus, 5m rest. Duration is the full work window.",
                            systemImage: "scope",
                            isOn: $optimizeFocus
                        )
                        if optimizeFocus {
                            InstrumentToggle(title: "Schedule break", detail: "Insert a rest after a run of sprints.", systemImage: "pause", isOn: $scheduleBreak)
                            if scheduleBreak {
                                HStack(spacing: 8) {
                                    NightField(title: "Sprints before break", text: $breakAfterSprints, keyboard: .numberPad)
                                    NightField(title: "Break minutes", text: $breakMinutes, keyboard: .numberPad)
                                }
                            }
                        }
                        labeled("Subtasks")
                        ForEach(subtasks) { item in
                            HStack {
                                Text(item.title).font(TypeScale.body).foregroundStyle(Theme.text)
                                Spacer()
                                Button { subtasks.removeAll { $0.id == item.id } } label: {
                                    Image(systemName: "xmark").foregroundStyle(Theme.quiet)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack(spacing: 8) {
                            NightField(title: "Enter subtask", text: $subtaskDraft)
                            Button(action: addSubtask) {
                                Image(systemName: "plus")
                                    .foregroundStyle(Theme.bg)
                                    .frame(width: 40, height: 40)
                                    .background(subtaskDraft.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.fill : Theme.lime)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                            .buttonStyle(.plain)
                            .disabled(subtaskDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        labeled("Priority")
                        NightChipRow(items: TaskPriority.allCases.map { ($0, $0.label) }, selected: priority) { priority = $0 }
                        labeled("Reminder")
                        NightChipRow(items: Self.reminders.map { ($0, $0) }, selected: reminder) { reminder = $0 }
                        labeled("Times per day")
                        NightChipRow(items: [1, 2, 3, 4].map { ($0, "\($0)×") }, selected: timesPerDay) { timesPerDay = $0 }
                        tagRow
                    }

                    Button(action: save) {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                            Text(existing == nil ? "Save habit protocol" : "Save habit protocol")
                        }
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.bg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(canSave ? Theme.lime : Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    Text("Added to the daily checklist and telemetry tracking")
                        .font(TypeScale.kicker)
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity)

                    if existing != nil {
                        if existing?.stake?.isLocked() == true {
                            Text(existing?.stake?.lockLabel ?? "Locked")
                                .font(TypeScale.bodySm)
                                .foregroundStyle(Theme.amber)
                                .frame(maxWidth: .infinity)
                        } else {
                            Button("Delete habit") { confirmDelete = true }
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.coral)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
        }
        .background(Theme.bg)
        .sheet(isPresented: $showDurationPicker) {
            durationSheet
                .presentationDetents([.medium])
                .preferredColorScheme(.dark)
        }
        .confirmationDialog("Delete this habit from every day?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete habit", role: .destructive) {
                if let existing { onDelete?(existing); dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: optimizeFocus) { _, on in
            if !on { scheduleBreak = false }
        }
    }

    private var verificationLabel: String {
        var parts: [String] = []
        if verification.locationOn { parts.append("Place") }
        if usageDraft.enabled { parts.append("\(usageDraft.minutes) min") }
        return parts.isEmpty ? "Off" : parts.joined(separator: " · ")
    }

    private var allocationLabel: String {
        let start = minutesFromClock(clockText) ?? 9 * 60
        let bucket = periodFromFields(time: clockText, period: nil).label
        return "\(bucket) block · \(formatClockLabel(start)) – \(formatClockLabel(start + durationMinutes))"
    }

    private var goalMenu: some View {
        VStack(alignment: .leading, spacing: 6) {
            labeled("Linked goal")
            Menu {
                Button("None") { goalId = nil }
                ForEach(goals) { goal in
                    Button(goal.title) { goalId = goal.id }
                }
            } label: {
                HStack {
                    Text(goals.first { $0.id == goalId }?.title ?? "None")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Image(systemName: "chevron.down").foregroundStyle(Theme.lime)
                }
                .padding(12)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            if let goalId {
                let attached = max(0, (routineCounts[goalId] ?? 0) - (existing?.goalId == goalId ? 1 : 0))
                if attached >= 2 {
                    Text(attached >= 4
                         ? "This goal already has \(attached) habits. Linking another may over-schedule the week."
                         : "This goal already has \(attached) habit\(attached == 1 ? "" : "s") attached.")
                        .font(TypeScale.bodySm)
                        .foregroundStyle(attached >= 4 ? Theme.coral : Theme.amber)
                }
            }
        }
    }

    private var tagRow: some View {
        HStack {
            Text("Tags").font(TypeScale.body).foregroundStyle(Theme.text)
            Spacer()
            ForEach(tags, id: \.self) { tag in
                Button { tags.removeAll { $0 == tag } } label: {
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
                    .font(TypeScale.bodySm)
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

    private var durationSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Duration")
                .font(TypeScale.kicker)
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(Theme.muted)
            Text("\(durationMinutes) min")
                .font(TypeScale.display)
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

    private func labeled(_ text: String) -> some View {
        Text(text)
            .font(TypeScale.labelMd)
            .tracking(1.3)
            .textCase(.uppercase)
            .foregroundStyle(Theme.muted)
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
        Task { await commit() }
    }

    private func commit() async {
        guard canSave else { return }
        var draft = stake
        await draft.resolvePlace()
        var proofDraft = verification
        await proofDraft.resolvePlace()
        let habitId = existing?.id ?? newId()
        let appOn = usageDraft.enabled
        let countedMinutes = AppUsageStore.shared.apply(draft: usageDraft, habitId: habitId)
        let proof = proofDraft.saved(appOn: appOn && countedMinutes != nil, appMinutes: countedMinutes ?? usageDraft.minutes)
        var settings: FocusSettings?
        if optimizeFocus {
            settings = FocusSettings.pomodoro
            if scheduleBreak {
                settings?.breakEverySprints = max(1, Int(breakAfterSprints) ?? 4)
                settings?.breakMinutes = max(5, Int(breakMinutes) ?? 15)
            }
        }
        let resolved = resolvedPattern
        let weekdayList = resolved == .custom || resolved == .weekly ? weekdays.sorted() : []
        var storedTags = tags.filter { HabitPillar(rawValue: $0) == nil && $0 != "calendar-block" }
        storedTags.append(pillar.rawValue)
        if calendarBlock { storedTags.append("calendar-block") }
        let wasTracking = existing.map { AppUsageStore.shared.isTracking($0.id) } ?? false
        let targetMinutes: Int?
        if appOn {
            targetMinutes = countedMinutes
        } else if wasTracking {
            targetMinutes = nil
        } else {
            targetMinutes = existing?.targetMinutesPerDay
        }
        let typedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedLocation = typedLocation.isEmpty ? proof?.address : typedLocation
        let habit = Habit(
            id: habitId,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            type: .positive,
            note: FocusSettings.embed(settings, into: note),
            repeat: resolved,
            repeatWeekday: resolved == .weekly ? weekdayList.first : nil,
            repeatWeekdays: resolved == .custom ? weekdayList : [],
            time: clockText,
            durationMinutes: durationMinutes > 0 ? durationMinutes : nil,
            period: periodFromFields(time: clockText, period: nil).rawValue,
            location: storedLocation,
            createdAt: existing?.createdAt ?? ISO8601DateFormatter().string(from: Date()),
            targetMinutesPerDay: targetMinutes,
            timesPerDay: timesPerDay,
            reminder: reminder,
            subtasks: subtasks,
            tags: storedTags,
            priority: priority,
            goalId: goalId,
            stake: StakeCommitment.resolved(draft: draft, existing: existing?.stake),
            verification: proof
        )
        onSave(habit)
        dismiss()
    }

    private var stakeDueToday: Bool {
        guard let existingStake = existing?.stake else { return true }
        let resolved = resolvedPattern
        let weekdayList = resolved == .custom || resolved == .weekly ? weekdays.sorted() : []
        return stakeIsDue(
            on: dateKey(),
            startsOn: existingStake.startsOn,
            pattern: resolved,
            weekdayTarget: resolved == .weekly ? weekdayList.first : nil,
            weekdays: resolved == .custom ? weekdayList : []
        )
    }

    private var resolvedPattern: RepeatPattern {
        guard repeatOn else { return .none }
        if weekdays == Set(0 ..< 7) { return .daily }
        if weekdays == Set(1 ... 5) { return .weekdays }
        if weekdays.count == 1 { return .weekly }
        return .custom
    }

    private static func initialDays(pattern: RepeatPattern, stored: Set<Int>, weekday: Int?) -> Set<Int> {
        switch pattern {
        case .daily: return Set(0 ..< 7)
        case .weekdays: return Set(1 ... 5)
        case .weekly: return Set([weekday ?? 1])
        case .custom: return stored.isEmpty ? Set(1 ... 5) : stored
        case .none: return stored.isEmpty ? Set(1 ... 5) : stored
        }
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

private enum HabitPillar: String, CaseIterable, Identifiable {
    case focus, health, routine, nutrition, recovery
    var id: String { rawValue }
    var label: String { rawValue }
    var symbol: String {
        switch self {
        case .focus: "brain.head.profile"
        case .health: "heart"
        case .routine: "arrow.triangle.2.circlepath"
        case .nutrition: "fork.knife"
        case .recovery: "moon.stars"
        }
    }

    static func from(tags: [String]) -> HabitPillar {
        tags.compactMap(HabitPillar.init(rawValue:)).first ?? .focus
    }
}
