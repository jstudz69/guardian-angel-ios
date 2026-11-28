import SwiftUI

struct StakeEditorSection: View {
    var noun: String
    var kind: String
    var refId: String?
    @Binding var draft: StakeDraft
    var existing: StakeCommitment?
    var missedCents: Int
    var unpaidCents: Int
    var dueChargeCents: Int?
    /// Habits and activities only count on their scheduled days. Goals count every day.
    var respectsSchedule: Bool = false
    var dueToday: Bool = true

    private var locked: Bool { existing?.isLocked() == true }
    private var previewCharge: Int { StakeCommitment.chargeCents(for: StakeCommitment.settleCents) }
    private let amounts = [5, 10, 25, 50, 100]
    private var underMinimum: Bool {
        !locked && draft.cents > 0 && draft.cents < StakeCommitment.minimumStakeCents
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(draft.enabled || locked ? stakeMoney(draft.cents) : "$0")
                    .font(TypeScale.display)
                    .tracking(-0.6)
                    .foregroundStyle(draft.enabled || locked ? Theme.coral : Theme.muted)
                Spacer()
                Text(locked ? "Collateral" : "Per miss")
                    .font(TypeScale.kicker)
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.amber)
            }
            Text("Charged for each day this \(noun) misses its \(draft.metric.label.lowercased()) target.")
                .font(TypeScale.bodySm)
                .foregroundStyle(Theme.muted)

            NightField(title: "Amount per miss", text: $draft.dollars, keyboard: .numberPad)
            Text(amountHint)
                .font(TypeScale.bodySm)
                .foregroundStyle(underMinimum ? Theme.coral : Theme.muted)

            HStack(spacing: 6) {
                ForEach(amounts, id: \.self) { amount in
                    let on = Int(draft.dollars.filter(\.isNumber)) == amount
                    Button {
                        guard !locked || amount * 100 >= (existing?.stakeCents ?? 0) else { return }
                        draft.dollars = String(amount)
                        draft.enabled = true
                    } label: {
                        Text("$\(amount)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(on ? Theme.bg : Theme.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(on ? Theme.lime : Theme.fill)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }

            InstrumentToggle(
                title: "Stake lock",
                detail: locked
                    ? (existing?.lockLabel ?? "Locked for \(StakeCommitment.lockDays) days")
                    : "Locks this \(noun) for \(StakeCommitment.lockDays) days. It cannot be deleted or made easier.",
                systemImage: "lock.fill",
                tint: Theme.amber,
                isOn: Binding(
                    get: { draft.enabled || locked },
                    set: { next in if !locked { draft.enabled = next } }
                )
            )

            if draft.enabled || locked {
                metricBlock
                placeBlock
                Text(explanation)
                    .font(TypeScale.bodySm)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if missedCents > 0 || unpaidCents > 0 {
                    Text(balanceLine)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if respectsSchedule && !dueToday {
                    Text(offDayLine)
                        .font(TypeScale.bodySm)
                        .foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if dueToday, let refId, let note = StakeWatch.shared.note(kind: kind, id: refId) {
                    if let health = note.health {
                        Text(health)
                            .font(TypeScale.bodySm)
                            .foregroundStyle(Theme.lime)
                    }
                    if let place = note.place {
                        Text(place)
                            .font(TypeScale.bodySm)
                            .foregroundStyle(note.placeHit == true ? Theme.lime : Theme.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .onChange(of: draft.target) { _, value in
            guard locked, let floor = existing?.targetKcal else { return }
            if (Int(value.filter(\.isNumber)) ?? 0) < floor { draft.target = String(floor) }
        }
        .onChange(of: draft.dollars) { _, value in
            guard locked, let floor = existing?.stakeCents else { return }
            let cents = (Int(value.filter(\.isNumber)) ?? 0) * 100
            if cents < floor { draft.dollars = String(floor / 100) }
        }
        .onChange(of: draft.metric) { old, new in
            guard !locked else {
                draft.metric = existing?.healthMetric ?? old
                return
            }
            if old.presets.map(String.init).contains(draft.target) {
                draft.target = String(new.presets.dropFirst().first ?? new.presets[0])
            }
        }
    }

    private var metricBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Apple Health")
                .font(TypeScale.kicker)
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(Theme.muted)
            Menu {
                ForEach(StakeHealthMetric.allCases) { metric in
                    Button(metric.label) {
                        guard !locked else { return }
                        draft.metric = metric
                    }
                }
            } label: {
                HStack {
                    Text(draft.metric.label)
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
                .padding(12)
                .background(Theme.fill)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Theme.hairlineStrong, lineWidth: 1))
            }
            .disabled(locked)
            NightField(title: draft.metric.unit, text: $draft.target, keyboard: .numberPad)
            HStack(spacing: 6) {
                ForEach(draft.metric.presets, id: \.self) { preset in
                    let on = Int(draft.target.filter(\.isNumber)) == preset
                    Button {
                        guard !locked || preset >= (existing?.targetKcal ?? 0) else { return }
                        draft.target = String(preset)
                    } label: {
                        Text(presetLabel(preset))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(on ? Theme.bg : Theme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(on ? Theme.lime : Theme.fill)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var placeBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            InstrumentToggle(
                title: "Check a place",
                detail: "While Trellis is open, see if you are at an address during these hours. \(draft.wiggleMinutes) min of wiggle room on each side.",
                systemImage: "mappin.and.ellipse",
                tint: Theme.ice,
                isOn: Binding(
                    get: { draft.placeOn },
                    set: { next in if !locked { draft.placeOn = next } }
                )
            )
            if draft.placeOn {
                AddressField(title: "Address", text: $draft.address)
                    .disabled(locked)
                HStack {
                    Text("From")
                        .font(TypeScale.labelMd)
                        .foregroundStyle(Theme.muted)
                    DatePicker("From", selection: $draft.windowStart, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .disabled(locked)
                    Text("Until")
                        .font(TypeScale.labelMd)
                        .foregroundStyle(Theme.muted)
                    DatePicker("Until", selection: $draft.windowEnd, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .disabled(locked)
                }
                .tint(Theme.lime)
                HStack(spacing: 6) {
                    ForEach(StakeDraft.wiggleChoices, id: \.self) { minutes in
                        let on = draft.wiggleMinutes == minutes
                        Button {
                            guard !locked else { return }
                            draft.wiggleMinutes = minutes
                        } label: {
                            Text("\(minutes)m")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(on ? Theme.bg : Theme.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(on ? Theme.lime : Theme.fill)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("A match is within about 300 m. The phone only checks while the app is open. A place result is saved here and does not bill a card.")
                    .font(TypeScale.bodySm)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presetLabel(_ preset: Int) -> String {
        let number = NumberFormatter()
        number.numberStyle = .decimal
        return number.string(from: NSNumber(value: preset)) ?? String(preset)
    }

    private var amountHint: String {
        if locked { return "This amount can only go up while the stake is locked." }
        if underMinimum { return "Minimum is $5. Saving uses $5." }
        return "Minimum $5."
    }

    private var offDayLine: String {
        "Off today. This \(noun) has no target until its next scheduled day."
    }

    private var explanation: String {
        let charge = stakeMoney(previewCharge)
        let metric = draft.metric
        let target = Int(draft.target.filter(\.isNumber)) ?? metric.presets[0]
        let opening = respectsSchedule
            ? "A scheduled day under \(target) \(metric.unit) adds this stake. A day this \(noun) is off is not a miss."
            : "Each day under \(target) \(metric.unit) adds this stake."
        return "\(opening) A day with no Apple Health reading is not a miss. The balance is kept until it reaches \(stakeMoney(StakeCommitment.settleCents)). That charge would be \(charge) on a US card, including the processing fee. A card is not billed from the app yet."
    }

    private var balanceLine: String {
        var parts = ["This \(noun) has \(stakeMoney(missedCents)) in open misses."]
        parts.append("Unpaid across your stakes is \(stakeMoney(unpaidCents)).")
        if let dueChargeCents {
            parts.append("A \(stakeMoney(dueChargeCents)) charge is waiting for a card.")
        }
        return parts.joined(separator: " ")
    }
}
