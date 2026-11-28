import SwiftUI

/// Location and app-time fields shared by the routine and activity editors.
struct VerificationDraft {
    var locationOn = false
    var address = ""
    var windowStart = StakeDraft.clock(hour: 17, minute: 0)
    var windowEnd = StakeDraft.clock(hour: 19, minute: 0)
    var wiggleMinutes = 15
    var latitude: Double?
    var longitude: Double?

    static func from(_ proof: ItemVerification?, around time: String?, address fallback: String?, duration: Int?) -> VerificationDraft {
        var draft = VerificationDraft()
        let seeded = StakeDraft.from(nil, around: time)
        draft.windowStart = seeded.windowStart
        if let duration, duration > 0,
           let end = Calendar.current.date(byAdding: .minute, value: duration, to: seeded.windowStart) {
            draft.windowEnd = end
        } else {
            draft.windowEnd = seeded.windowEnd
        }
        if let proof, proof.locationOn {
            draft.locationOn = true
            draft.address = proof.address ?? ""
            draft.wiggleMinutes = proof.wiggleMinutes
            draft.latitude = proof.latitude
            draft.longitude = proof.longitude
            if let start = clock(proof.windowStart) { draft.windowStart = start }
            if let end = clock(proof.windowEnd) { draft.windowEnd = end }
        } else {
            draft.address = fallback?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        return draft
    }

    mutating func resolvePlace() async {
        guard locationOn else { return }
        guard let coordinate = await StakePlace.coordinate(for: address) else { return }
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    func saved(appOn: Bool, appMinutes: Int) -> ItemVerification? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = locationOn && !trimmed.isEmpty
        guard place || appOn else { return nil }
        return ItemVerification(
            locationOn: place,
            address: place ? trimmed : nil,
            latitude: place ? latitude : nil,
            longitude: place ? longitude : nil,
            windowStart: place ? clockString(windowStart) : nil,
            windowEnd: place ? clockString(windowEnd) : nil,
            wiggleMinutes: min(120, max(0, wiggleMinutes)),
            appTimeOn: appOn,
            appMinutes: max(1, appMinutes)
        )
    }

    private func clockString(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private static func clock(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let parts = raw.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0 ... 23).contains(hour), (0 ... 59).contains(minute) else { return nil }
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())
    }
}

struct VerificationSection: View {
    @Binding var draft: VerificationDraft
    @Binding var usage: ForegroundUsageDraft
    var itemId: String?
    var kind: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Either condition checks this off on a scheduled day.")
                .font(TypeScale.bodySm)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            locationBlock
            ForegroundUsageSection(draft: $usage, itemId: itemId)
        }
    }

    private var locationBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            InstrumentToggle(
                title: "Location",
                detail: "During these hours, being at this address checks the day off. About 300 m counts. Trellis has to be open to check.",
                systemImage: "mappin.and.ellipse",
                tint: Theme.ice,
                isOn: $draft.locationOn
            )
            if draft.locationOn {
                AddressField(title: "Address", text: $draft.address)
                HStack {
                    Text("From")
                        .font(TypeScale.labelMd)
                        .foregroundStyle(Theme.muted)
                    DatePicker("From", selection: $draft.windowStart, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Text("Until")
                        .font(TypeScale.labelMd)
                        .foregroundStyle(Theme.muted)
                    DatePicker("Until", selection: $draft.windowEnd, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .tint(Theme.lime)
                HStack(spacing: 6) {
                    ForEach(StakeDraft.wiggleChoices, id: \.self) { minutes in
                        let on = draft.wiggleMinutes == minutes
                        Button {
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
                Text("\(draft.wiggleMinutes) min of wiggle room on each side of the window.")
                    .font(TypeScale.bodySm)
                    .foregroundStyle(Theme.muted)
                if let itemId, let note = StakeWatch.shared.note(kind: kind, id: itemId, verify: true), let place = note.place {
                    Text(place)
                        .font(TypeScale.bodySm)
                        .foregroundStyle(note.placeHit == true ? Theme.lime : Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
