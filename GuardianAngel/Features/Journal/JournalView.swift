import SwiftUI

struct JournalView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @State private var bodyText = ""
    @State private var mood: Mood = .good
    @State private var writing = false
    @State private var savedAt: String?

    private var today: String { dateKey() }

    var body: some View {
        let entries = store.data.journalEntries.sorted { $0.createdAt > $1.createdAt }
        let todayEntry = entries.first { $0.createdAt.prefix(10) == today }
        let monthCount = entries.filter { $0.createdAt.prefix(7) == String(today.prefix(7)) }.count
        let currentMood = todayEntry.flatMap { Mood(rawValue: $0.mood) } ?? mood
        let spark = entries.prefix(8).reversed().map(\.mood)

        VStack(spacing: 0) {
            NightHeader(
                tab: .journal,
                eyebrow: "Journal · \(monthLabel())",
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .bottom, spacing: 16) {
                            Text(currentMood.label)
                                .font(.system(size: 56, weight: .medium))
                                .tracking(-1.5)
                                .foregroundStyle(Theme.text)
                            VStack(alignment: .leading, spacing: 4) {
                                NightKicker(text: "Mood")
                                Text("\(monthCount) entries this month")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(.bottom, 6)
                        }
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(Array(spark.enumerated()), id: \.offset) { _, value in
                                Rectangle()
                                    .fill(value >= 4 ? Theme.lime : Theme.text.opacity(0.22))
                                    .frame(height: 8 + CGFloat(value) * 5)
                            }
                        }
                        .frame(height: 34, alignment: .bottom)
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    VStack(alignment: .leading, spacing: 10) {
                        NightKicker(text: "Tonight’s prompt")
                        Text(todayEntry == nil
                             ? "How was today? One honest sentence is enough."
                             : "The walk helped yesterday. What made it easier to go?")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.text.opacity(0.9))
                        NightAction(label: todayEntry == nil ? "Write entry" : "Edit entry") {
                            writing = true
                            if let todayEntry {
                                bodyText = todayEntry.body
                                mood = Mood(rawValue: todayEntry.mood) ?? .good
                            }
                        }
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    HStack {
                        NightKicker(text: "Recent")
                        Spacer()
                        NightKicker(text: "Mood")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                    ForEach(Array(entries.prefix(8))) { entry in
                        let isToday = entry.createdAt.prefix(10) == today
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(isToday ? "Today" : Formatters.shortDay(entry.createdAt))
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.faint)
                                Spacer()
                                Text(entry.moodLabel)
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(isToday ? Theme.lime : Theme.faint)
                            }
                            Text(entry.body.isEmpty ? entry.title : "“\(entry.body)”")
                                .font(.system(size: 16))
                                .foregroundStyle(isToday ? Theme.text.opacity(0.9) : Theme.muted)
                                .lineLimit(3)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(isToday ? Theme.urgentFill : Color.clear)
                        .overlay(alignment: .leading) {
                            if isToday { Rectangle().fill(Theme.lime).frame(width: 3) }
                        }
                        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                    if entries.isEmpty {
                        Text("No entries yet.")
                            .font(TypeScale.body)
                            .foregroundStyle(Theme.muted)
                            .padding(20)
                    }
                }
                .padding(.bottom, 88)
            }
        }
        .background(Theme.bg)
        .sheet(isPresented: $writing) {
            writeSheet(todayEntry: todayEntry)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
        .onAppear {
            if let todayEntry {
                bodyText = todayEntry.body
                mood = Mood(rawValue: todayEntry.mood) ?? .good
            }
        }
    }

    private func writeSheet(todayEntry: JournalEntry?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NightKicker(text: "How was today?")
            HStack(spacing: 8) {
                ForEach(Mood.composer) { item in
                    NightChip(label: item.label, on: mood == item) { mood = item }
                }
            }
            TextEditor(text: $bodyText)
                .frame(minHeight: 140)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Theme.fill)
                .foregroundStyle(Theme.text)
                .tint(Theme.lime)
            NightAction(label: "Save entry", enabled: !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                let text = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { await store.saveJournal(body: text, mood: mood.rawValue, existing: todayEntry) }
                savedAt = Date().formatted(date: .omitted, time: .shortened)
                writing = false
            }
            if let savedAt {
                Text("Saved \(savedAt)").font(TypeScale.kicker).foregroundStyle(Theme.faint)
            }
            Spacer()
        }
        .padding(24)
        .background(Theme.bg)
    }
}
