import Foundation

struct FocusSettings: Hashable, Codable {
    var focusMinutes: Int
    var restMinutes: Int
    var breakEverySprints: Int?
    var breakMinutes: Int?

    static let pomodoro = FocusSettings(focusMinutes: 25, restMinutes: 5, breakEverySprints: nil, breakMinutes: nil)

    var marker: String {
        var body = "\(focusMinutes),\(restMinutes)"
        if let every = breakEverySprints, let minutes = breakMinutes, every > 0, minutes > 0 {
            body += ";\(every)x\(minutes)"
        }
        return "[focus:\(body)]"
    }

    static func parse(from note: String?) -> FocusSettings? {
        guard let note, let start = note.range(of: "[focus:") else { return nil }
        guard let end = note[start.lowerBound...].firstIndex(of: "]") else { return nil }
        let inner = String(note[note.index(start.lowerBound, offsetBy: 7) ..< end])
        let parts = inner.split(separator: ";", omittingEmptySubsequences: false)
        guard let times = parts.first else { return nil }
        let pair = times.split(separator: ",")
        guard pair.count >= 2, let focus = Int(pair[0]), let rest = Int(pair[1]) else { return nil }
        var every: Int?
        var brk: Int?
        if parts.count > 1 {
            let breakParts = parts[1].split(separator: "x")
            if breakParts.count == 2 {
                every = Int(breakParts[0])
                brk = Int(breakParts[1])
            }
        }
        return FocusSettings(
            focusMinutes: max(10, min(focus, 90)),
            restMinutes: max(0, min(rest, 30)),
            breakEverySprints: every.map { max(1, $0) },
            breakMinutes: brk.map { max(5, $0) }
        )
    }

    static func stripped(_ note: String?) -> String? {
        guard var note, let start = note.range(of: "[focus:") else {
            let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : note
        }
        guard let end = note[start.lowerBound...].firstIndex(of: "]") else { return note }
        note.removeSubrange(start.lowerBound ... end)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func embed(_ settings: FocusSettings?, into note: String?) -> String? {
        let user = stripped(note)
        guard let settings else { return user }
        if let user, !user.isEmpty { return "\(settings.marker) \(user)" }
        return settings.marker
    }
}

struct FocusBlock: Identifiable, Equatable {
    enum Kind: String {
        case focus, rest, `break`
    }

    var id: String
    var kind: Kind
    var title: String
    var time: String
    var minutes: Int
    var sprintIndex: Int
}

enum FocusEngine {
    static let defaultWindowMinutes = 120
    static let minimumFocusMinutes = 10
    /// Focus plus rests shorter than this counts as one run. A longer pause resets it.
    static let workCapMinutes = 120
    /// A pause at least this long resets a work run. Shorter pomodoro rests do not.
    static let minimumBreakMinutes = 15
    private static let restOverrideTokens: Set<String> = [
        "lunch", "rest", "break", "nap", "dinner", "breakfast", "brunch", "supper"
    ]

    /// Lunch, Rest, and similar scheduled blocks take the slot; work sprints skip them.
    static func isRestOverride(_ title: String) -> Bool {
        let tokens = title.lowercased().split { !$0.isLetter }.map(String.init)
        return tokens.contains { restOverrideTokens.contains($0) }
    }

    /// Desk work on the clock. Meals, sleep, and travel do not extend a work run.
    static func countsAsWork(_ title: String) -> Bool {
        if isRestOverride(title) { return false }
        if ScheduleLayout.isWakeTitle(title) || ScheduleLayout.isSleepTitle(title) { return false }
        let name = title.lowercased()
        if name.hasPrefix("commute") || name == "wrap the day" { return false }
        return true
    }

    static func isGeneratedWorkTitle(_ title: String) -> Bool {
        let name = title.lowercased()
        return name == "deep work"
            || name == "work on"
            || name.hasPrefix("work on ")
            || name == "more time on"
            || name.hasPrefix("more time on ")
    }

    /// Work longer than the cap, split into segments with a real break between them.
    static func workSegments(workMinutes: Int) -> [(offset: Int, minutes: Int)] {
        let work = max(0, workMinutes)
        guard work > workCapMinutes else { return [(0, max(work, 1))] }
        var segments: [(Int, Int)] = []
        var offset = 0
        var left = work
        while left > 0 {
            let chunk = min(workCapMinutes, left)
            segments.append((offset, chunk))
            offset += chunk
            left -= chunk
            if left > 0 { offset += minimumBreakMinutes }
        }
        return segments
    }

    static func breakPadding(workMinutes: Int) -> Int {
        let segments = workSegments(workMinutes: workMinutes)
        guard let last = segments.last else { return 0 }
        return max(0, last.offset + last.minutes - max(workMinutes, 1))
    }

    static func blocks(
        title: String,
        parentId: String,
        startClock: String,
        durationMinutes: Int,
        settings: FocusSettings,
        events: [CalendarEvent],
        extraBusy: [(Int, Int)] = [],
        date: String
    ) -> [FocusBlock] {
        guard let start = minutesFromClock(startClock) else { return [] }
        let windowEnd = start + max(minimumFocusMinutes, durationMinutes)
        var busy = busyWindows(events, date: date, window: (start, windowEnd))
        busy.append(contentsOf: clip(extraBusy, to: (start, windowEnd)))
        let gaps = freeGaps(in: (start, windowEnd), subtracting: busy)
        return fill(gaps: gaps, title: title, parentId: parentId, settings: settings)
    }

    private static func fill(
        gaps: [(Int, Int)],
        title: String,
        parentId: String,
        settings: FocusSettings
    ) -> [FocusBlock] {
        var blocks: [FocusBlock] = []
        var sprints = 0
        var needLongBreak = false
        var lastEnd: Int?
        var continuous = 0

        func emit(_ kind: FocusBlock.Kind, start: Int, minutes: Int, sprint: Int) {
            let suffix: String
            switch kind {
            case .focus: suffix = "focus"
            case .rest: suffix = "rest"
            case .break: suffix = "break"
            }
            let label: String
            switch kind {
            case .focus: label = title
            case .rest: label = "Rest"
            case .break: label = "Break"
            }
            blocks.append(
                FocusBlock(
                    id: "\(parentId):\(suffix):\(sprint)",
                    kind: kind,
                    title: label,
                    time: clockFromMinutes(start),
                    minutes: minutes,
                    sprintIndex: sprint
                )
            )
        }

        for gap in gaps {
            var cursor = gap.0
            if let lastEnd {
                let hole = gap.0 - lastEnd
                if hole >= minimumBreakMinutes { continuous = 0 }
                if needLongBreak, let brk = settings.breakMinutes, hole >= brk {
                    needLongBreak = false
                }
            }

            while cursor < gap.1 {
                let remaining = gap.1 - cursor
                let focusLen = min(settings.focusMinutes, remaining)
                let capBreak = max(minimumBreakMinutes, settings.breakMinutes ?? minimumBreakMinutes)
                if focusLen >= minimumFocusMinutes, continuous + focusLen > workCapMinutes {
                    needLongBreak = true
                }

                if needLongBreak {
                    let brk = continuous + min(focusLen, settings.focusMinutes) > workCapMinutes
                        ? capBreak
                        : max(1, settings.breakMinutes ?? capBreak)
                    if remaining >= brk {
                        emit(.break, start: cursor, minutes: brk, sprint: max(sprints, 1))
                        cursor += brk
                        lastEnd = cursor
                        needLongBreak = false
                        if brk >= minimumBreakMinutes {
                            continuous = 0
                        } else {
                            continuous += brk
                        }
                        continue
                    }
                    break
                }

                if focusLen < minimumFocusMinutes { break }

                sprints += 1
                emit(.focus, start: cursor, minutes: focusLen, sprint: sprints)
                cursor += focusLen
                lastEnd = cursor
                continuous += focusLen

                if let every = settings.breakEverySprints, every > 0, (settings.breakMinutes ?? 0) > 0, sprints % every == 0 {
                    needLongBreak = true
                }

                let after = gap.1 - cursor
                if after <= 0 { break }
                if needLongBreak { continue }

                let restLen = min(settings.restMinutes, after)
                if restLen >= 3, settings.restMinutes > 0 {
                    emit(.rest, start: cursor, minutes: restLen, sprint: sprints)
                    cursor += restLen
                    lastEnd = cursor
                    if restLen >= minimumBreakMinutes {
                        continuous = 0
                    } else {
                        continuous += restLen
                    }
                }
            }
        }

        return blocks
    }

    private static func busyWindows(_ events: [CalendarEvent], date: String, window: (Int, Int)) -> [(Int, Int)] {
        events.compactMap { event in
            guard event.localDayKey == date, !event.allDay else { return nil }
            guard let start = event.startMinutes, let end = event.endMinutes else { return nil }
            let clipped = (max(start, window.0), min(max(start + 15, end), window.1))
            guard clipped.0 < clipped.1 else { return nil }
            return clipped
        }
    }

    private static func clip(_ intervals: [(Int, Int)], to window: (Int, Int)) -> [(Int, Int)] {
        intervals.compactMap { interval in
            let clipped = (max(interval.0, window.0), min(interval.1, window.1))
            guard clipped.0 < clipped.1 else { return nil }
            return clipped
        }
    }

    private static func freeGaps(in window: (Int, Int), subtracting busy: [(Int, Int)]) -> [(Int, Int)] {
        var merged: [(Int, Int)] = []
        for interval in busy.sorted(by: { $0.0 < $1.0 }) {
            if let last = merged.last, interval.0 <= last.1 {
                merged[merged.count - 1].1 = max(last.1, interval.1)
            } else {
                merged.append(interval)
            }
        }
        var gaps: [(Int, Int)] = []
        var cursor = window.0
        for interval in merged {
            if interval.0 > cursor { gaps.append((cursor, interval.0)) }
            cursor = max(cursor, interval.1)
        }
        if cursor < window.1 { gaps.append((cursor, window.1)) }
        return gaps
    }
}
