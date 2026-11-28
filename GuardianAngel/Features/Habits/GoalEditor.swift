import SwiftUI

struct GoalEditor: View {
    var existing: Goal?
    var onSave: (Goal) -> Void
    var onDelete: ((Goal) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppDataStore.self) private var store
    @State private var title: String
    @State private var description: String
    @State private var startDateValue: Date
    @State private var hasTargetDate: Bool
    @State private var targetDateValue: Date
    @State private var targetValue: String
    @State private var currentValue: String
    @State private var unit: String
    @State private var project: String
    @State private var imageColor: String
    @State private var importance: String
    @State private var gains: String
    @State private var price: String
    @State private var risks: String
    @State private var obstacles: String
    @State private var subgoals: [Subgoal]
    @State private var subgoalDraft = ""
    @State private var confirmDelete = false
    @State private var stake: StakeDraft

    static let colors = ["#C5D9A4", "#E8D5A3", "#D4C4A8", "#B8C9A0", "#E5C9A8", "#A8C5B0"]

    init(existing: Goal?, onSave: @escaping (Goal) -> Void, onDelete: ((Goal) -> Void)? = nil) {
        self.existing = existing
        self.onSave = onSave
        self.onDelete = onDelete
        let goal = existing
        _title = State(initialValue: goal?.title ?? "")
        _description = State(initialValue: goal?.description ?? "")
        _startDateValue = State(initialValue: parseDateKey(goal?.startDate) ?? Date())
        _hasTargetDate = State(initialValue: parseDateKey(goal?.dueDate) != nil)
        _targetDateValue = State(initialValue: parseDateKey(goal?.dueDate) ?? Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date())
        _targetValue = State(initialValue: goal?.targetValue.map { String($0) } ?? "")
        _currentValue = State(initialValue: String(goal?.currentValue ?? goal?.startingValue ?? 0))
        _unit = State(initialValue: goal?.unit ?? "")
        _project = State(initialValue: goal?.project ?? "")
        _imageColor = State(initialValue: goal?.imageColor ?? Self.colors.randomElement() ?? Self.colors[0])
        _importance = State(initialValue: goal?.reflection?.importance ?? "")
        _gains = State(initialValue: goal?.reflection?.gains ?? "")
        _price = State(initialValue: goal?.reflection?.price ?? "")
        _risks = State(initialValue: goal?.reflection?.risks ?? "")
        _obstacles = State(initialValue: goal?.reflection?.obstacles ?? "")
        _subgoals = State(initialValue: goal?.subgoals ?? [])
        _stake = State(initialValue: StakeDraft.from(goal?.stake))
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    NightKicker(text: "Accountability // escrow protocol", color: Theme.lime)
                    Text(existing == nil ? "Commitment & Stakes" : (title.isEmpty ? "Commitment" : title))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                Spacer()
                Button("CANCEL") { dismiss() }
                    .textCase(.uppercase)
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
                    Rectangle()
                        .fill(Color(hex: imageColor) ?? Theme.lime)
                        .frame(height: 72)
                        .overlay(alignment: .bottomLeading) {
                            Text(title.isEmpty ? "Goal" : title)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(Theme.bg)
                                .padding(14)
                        }

                    NightField(title: "Enter goal", text: $title)
                    TextField("What does this look like when it’s done?", text: $description, axis: .vertical)
                        .lineLimit(3 ... 6)
                        .padding(14)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                        .tint(Theme.lime)

                    fieldLabel("Banner")
                    HStack(spacing: 8) {
                        ForEach(Self.colors, id: \.self) { color in
                            Button {
                                imageColor = color
                            } label: {
                                Circle()
                                    .fill(Color(hex: color) ?? Theme.lime)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        Circle().stroke(imageColor == color ? Theme.text : Color.clear, lineWidth: 2)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    NightDateField(title: "Start date", date: $startDateValue)
                    NightDateField(title: "Target date", date: $targetDateValue, enabled: $hasTargetDate)

                    fieldLabel("Progress")
                    if existing != nil {
                        NightField(title: "Current progress", text: $currentValue, keyboard: .decimalPad)
                    }
                    NightField(title: "Target value", text: $targetValue, keyboard: .decimalPad)
                    NightField(title: "Unit (pages, kg, $)", text: $unit)
                    NightField(title: "Project (optional)", text: $project)

                    ProtocolSection(title: "Stake  //  Escrow", trailing: stake.enabled ? stakeMoney(stake.cents) : "Off", trailingColor: Theme.coral) {
                        StakeEditorSection(
                            noun: "goal",
                            kind: "goal",
                            refId: existing?.id,
                            draft: $stake,
                            existing: existing?.stake,
                            missedCents: existing.map { store.missedStakeCents(kind: "goal", refId: $0.id) } ?? 0,
                            unpaidCents: store.unpaidStakeCents,
                            dueChargeCents: store.dueStakeChargeCents
                        )
                    }

                    ProtocolSection(title: "Subgoals") {
                    ForEach($subgoals) { $subgoal in
                        HStack(spacing: 10) {
                            Button {
                                subgoal.done.toggle()
                            } label: {
                                ZStack {
                                    Rectangle()
                                        .stroke(subgoal.done ? Theme.lime : Theme.text.opacity(0.4), lineWidth: 1)
                                        .background(subgoal.done ? Theme.lime : Color.clear)
                                        .frame(width: 18, height: 18)
                                    if subgoal.done {
                                        Text("✓").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.bg)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            TextField("Subgoal", text: $subgoal.title)
                                .foregroundStyle(Theme.text)
                            Button("×") {
                                subgoals.removeAll { $0.id == subgoal.id }
                            }
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.coral)
                        }
                        .padding(12)
                        .background(Theme.fill)
                    }
                    HStack(spacing: 8) {
                        TextField("Add a subgoal", text: $subgoalDraft)
                            .padding(14)
                            .background(Theme.fill)
                            .foregroundStyle(Theme.text)
                            .tint(Theme.lime)
                        Button("Add") { addSubgoal() }
                            .font(TypeScale.kicker)
                            .foregroundStyle(subgoalDraft.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.quiet : Theme.lime)
                            .disabled(subgoalDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    }

                    ProtocolSection(title: "Dig deeper", startsOpen: false) {
                    deeperField("Why is this goal so important or significant to you?", text: $importance)
                    deeperField("What would you gain by achieving this goal?", text: $gains)
                    deeperField("What’s the price you are willing to pay to achieve this goal?", text: $price)
                    deeperField("What risks would you take while pursuing this goal?", text: $risks)
                    deeperField("What are possible obstacles?", text: $obstacles)

                    }

                    NightAction(label: existing == nil ? "Lock escrow commitment" : "Save commitment", enabled: canSave, action: save)
                    if existing != nil {
                        if existing?.stake?.isLocked() == true {
                            Text(existing?.stake?.lockLabel ?? "Locked")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.amber)
                                .frame(maxWidth: .infinity)
                        } else {
                            Button("Delete goal") { confirmDelete = true }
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
        .confirmationDialog("Delete this goal? This cannot be undone.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete goal", role: .destructive) {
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

    private func deeperField(_ question: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            TextField("Write it down", text: text, axis: .vertical)
                .lineLimit(3 ... 8)
                .padding(14)
                .background(Theme.fill)
                .foregroundStyle(Theme.text)
                .tint(Theme.lime)
        }
    }

    private func addSubgoal() {
        let title = subgoalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        subgoals.append(Subgoal(id: newId(), title: title, done: false))
        subgoalDraft = ""
    }

    private func cleaned(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func save() {
        guard canSave else { return }
        Task { await commit() }
    }

    private func commit() async {
        guard canSave else { return }
        var draft = stake
        await draft.resolvePlace()
        let start = Double(currentValue.trimmingCharacters(in: .whitespaces)) ?? 0
        let target = Double(targetValue.trimmingCharacters(in: .whitespaces))
        let reflection = GoalReflection(
            importance: cleaned(importance),
            gains: cleaned(gains),
            price: cleaned(price),
            risks: cleaned(risks),
            obstacles: cleaned(obstacles)
        )
        let hasReflection = [
            reflection.importance,
            reflection.gains,
            reflection.price,
            reflection.risks,
            reflection.obstacles
        ].contains { $0 != nil }
        let goal = Goal(
            id: existing?.id ?? newId(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            currentValue: start,
            targetValue: target,
            completed: existing?.completed ?? false,
            description: cleaned(description),
            source: existing?.source.isEmpty == false ? existing!.source : "behavior",
            unit: cleaned(unit),
            dueDate: hasTargetDate ? dateKey(targetDateValue) : nil,
            startDate: dateKey(startDateValue),
            startingValue: existing?.startingValue ?? start,
            project: cleaned(project),
            reflection: hasReflection ? reflection : nil,
            createdAt: existing?.createdAt.isEmpty == false
                ? existing!.createdAt
                : ISO8601DateFormatter().string(from: Date()),
            imageColor: imageColor,
            subgoals: subgoals.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
            stake: StakeCommitment.resolved(draft: draft, existing: existing?.stake)
        )
        onSave(goal)
        dismiss()
    }
}
