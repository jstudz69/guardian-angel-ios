import SwiftUI

struct JournalView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(WellnessStore.self) private var wellness
    @State private var bodyText = ""
    @State private var mood: Mood = .good
    @State private var savedAt: String?

    private var today: String { dateKey() }

    var body: some View {
        let entries = store.data.journalEntries.sorted { $0.createdAt > $1.createdAt }
        let todayEntry = entries.first { $0.createdAt.prefix(10) == today }
        let monthEntries = entries.filter { $0.createdAt.prefix(7) == String(today.prefix(7)) }
        let scored = monthEntries.filter { $0.mood >= 4 }.count
        let rate = monthEntries.isEmpty ? 0 : Int((Double(scored) / Double(monthEntries.count) * 100).rounded())

        VStack(spacing: 0) {
            NightHeader(
                tab: .journal,
                actionLabel: "+ New",
                onAction: {
                    bodyText = ""
                    mood = .good
                },
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        NightKicker(text: "Log entry · \(Formatters.shortDay(today))")
                        Spacer()
                    }
                    .padding(.horizontal, 2)

                    moodBay
                    promptBay(todayEntry: todayEntry)
                    if let guidance = wellness.profile?.guidance, !guidance.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            NightKicker(text: "AI sentiment synthesis", color: Theme.lime)
                            Text(guidance)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text.opacity(0.9))
                            if wellness.profile?.localFallback == true {
                                Text("Local read")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Theme.dim)
                            }
                        }
                        .padding(14)
                        .instrumentCard()
                    }

                    archiveBay(monthEntries: monthEntries, rate: rate)
                    historyBay(entries: entries)
                    if let savedAt {
                        Text("Saved \(savedAt)")
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.faint)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 108)
            }
        }
        .background(Theme.bg)
        .onAppear {
            if let todayEntry {
                bodyText = todayEntry.body
                mood = Mood(rawValue: todayEntry.mood) ?? .good
            }
        }
    }

    private var moodBay: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Daily state of mind", color: Theme.lime)
                Spacer()
                NightKicker(text: "Vector // active")
            }
            moodGrid
            HStack {
                NightKicker(text: "Arousal intensity")
                Spacer()
                Text("\(mood.rawValue)/5")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.lime)
            }
            NightSegments(filled: mood.rawValue * 2, total: 10)
        }
        .padding(14)
        .instrumentCard()
    }

    private var moodGrid: some View {
        let rows: [[Mood]] = [
            [.good, .okay, .great],
            [.low, .struggling],
        ]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(rows[0]) { item in
                    moodChip(item)
                }
            }
            HStack(spacing: 8) {
                ForEach(rows[1]) { item in
                    moodChip(item)
                }
                Spacer()
            }
        }
    }

    private func moodChip(_ item: Mood) -> some View {
        Button {
            mood = item
        } label: {
            Text(displayMood(item))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(mood == item ? Theme.bg : Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(mood == item ? Theme.lime : Theme.text.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(mood == item ? Theme.lime : Theme.text.opacity(0.12), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func promptBay(todayEntry: JournalEntry?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NightKicker(text: "Primary cognitive vector", color: Theme.lime)
            Text(todayEntry == nil
                 ? "What was the single highest leverage decision you executed today?"
                 : "The last entry is in. What changed since you wrote it?")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.text)
            TextEditor(text: $bodyText)
                .frame(minHeight: 110)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(red: 19 / 255, green: 18 / 255, blue: 14 / 255))
                .foregroundStyle(Theme.text)
                .tint(Theme.lime)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).stroke(Theme.text.opacity(0.15), lineWidth: 1)
                }
            HStack {
                Text(savedAt == nil ? "Autosave on save" : "Saved \(savedAt ?? "")")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.dim)
                Spacer()
                Text("\(bodyText.count) characters")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
            }
            NightAction(label: todayEntry == nil ? "Save entry" : "Update entry", enabled: !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                let text = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { await store.saveJournal(body: text, mood: mood.rawValue, existing: todayEntry) }
                savedAt = Date().formatted(date: .omitted, time: .shortened)
            }
        }
        .padding(14)
        .instrumentCard()
    }

    private func archiveBay(monthEntries: [JournalEntry], rate: Int) -> some View {
        let days = lastSeven()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "\(monthLabel()) archive · \(monthEntries.count) entries")
                Spacer()
                Text("\(rate)% high")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.lime)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days, id: \.self) { day in
                    let entry = store.data.journalEntries.first { $0.createdAt.prefix(10) == day }
                    let moodValue = entry?.mood ?? 0
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(moodValue >= 4 ? Theme.lime : moodValue > 0 ? Theme.lime.opacity(0.35) : Theme.text.opacity(0.08))
                            .frame(height: moodValue == 0 ? 8 : CGFloat(10 + moodValue * 10))
                        Text(weekdayLetter(day))
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 86, alignment: .bottom)
        }
        .padding(14)
        .instrumentCard()
    }

    private func historyBay(entries: [JournalEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                NightKicker(text: "Historical logs")
                Spacer()
                NightKicker(text: entries.isEmpty ? "0" : "Latest \(min(6, entries.count)) of \(entries.count)")
            }
            if entries.isEmpty {
                Text("No entries yet. The prompt above writes today’s log.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
            ForEach(Array(entries.prefix(6))) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Formatters.shortDay(entry.createdAt))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        StatusBadge(text: displayMood(Mood(rawValue: entry.mood) ?? .okay), color: entry.mood >= 4 ? Theme.lime : Theme.amber)
                    }
                    Text("“\(entry.body.isEmpty ? entry.title : entry.body)”")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .lineLimit(3)
                }
                .padding(.vertical, 6)
            }
        }
        .padding(14)
        .instrumentCard()
    }

    private func displayMood(_ mood: Mood) -> String {
        switch mood {
        case .struggling: "Overwhelmed"
        case .low: "Fatigued"
        case .okay: "Calm"
        case .good: "Focused"
        case .great: "Energized"
        }
    }

    private func lastSeven() -> [String] {
        (0 ..< 7).map { addDays(today, -6 + $0) }
    }

    private func weekdayLetter(_ key: String) -> String {
        let names = ["S", "M", "T", "W", "T", "F", "S"]
        let index = weekday(of: key)
        return names[index]
    }
}
