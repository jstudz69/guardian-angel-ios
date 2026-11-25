import SwiftUI

struct StakeEditorSection: View {
    var noun: String
    @Binding var enabled: Bool
    @Binding var targetKcal: String
    @Binding var stakeDollars: String
    var existing: StakeCommitment?
    var missedCents: Int
    var unpaidCents: Int
    var dueChargeCents: Int?

    private var locked: Bool { existing?.isLocked() == true }
    private var previewCharge: Int { StakeCommitment.chargeCents(for: StakeCommitment.settleCents) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                NightKicker(text: "Stake", color: Theme.faint)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            .padding(.top, 8)

            HStack(spacing: 8) {
                NightChip(label: "On", on: enabled) {
                    if !locked { enabled = true }
                }
                NightChip(label: "Off", on: !enabled) {
                    if !locked { enabled = false }
                }
                if let label = existing?.lockLabel {
                    Text(label)
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.amber)
                }
            }

            if enabled || locked {
                NightField(title: "Active calories a day", text: $targetKcal, keyboard: .numberPad)
                    .disabled(locked && (Int(targetKcal) ?? 0) < (existing?.targetKcal ?? 0))
                NightChipRow(
                    items: [300, 500, 750].map { ($0, "\($0)") },
                    selected: Int(targetKcal)
                ) { pick in
                    guard !locked || pick >= (existing?.targetKcal ?? 0) else { return }
                    targetKcal = String(pick)
                }

                NightField(title: "Stake per miss ($)", text: $stakeDollars, keyboard: .decimalPad)
                NightChipRow(
                    items: [5, 10, 30].map { ($0, "$\($0)") },
                    selected: Int(stakeDollars)
                ) { pick in
                    guard !locked || pick * 100 >= (existing?.stakeCents ?? 0) else { return }
                    stakeDollars = String(pick)
                }

                Text(explanation)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if missedCents > 0 || unpaidCents > 0 {
                    Text(balanceLine)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: targetKcal) { _, value in
            guard locked, let floor = existing?.targetKcal else { return }
            if (Int(value) ?? 0) < floor { targetKcal = String(floor) }
        }
        .onChange(of: stakeDollars) { _, value in
            guard locked, let floor = existing?.stakeCents else { return }
            let cents = Int((Double(value) ?? 0) * 100)
            if cents < floor { stakeDollars = String(floor / 100) }
        }
    }

    private var explanation: String {
        let charge = stakeMoney(previewCharge)
        let lock = "Turning this on locks the \(noun) for \(StakeCommitment.lockDays) days, so it can't be deleted or made easier."
        return "Each day under the calorie target adds the stake. A day with no Apple Health reading is not a miss. The balance is recorded until it reaches \(stakeMoney(StakeCommitment.settleCents)). That charge would be \(charge) on a US card, including the processing fee. A card is not billed from the app yet. \(lock)"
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
