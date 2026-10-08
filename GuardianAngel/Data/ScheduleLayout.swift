import Foundation

struct ScheduleRequest {
    var id: String
    var title: String
    var time: String?
    var period: DayPeriod
    /// Clock time to reserve, including a break inserted inside a long flexible block.
    var durationMinutes: Int
    /// Work to perform. Shorter than `durationMinutes` when a break is reserved inside it.
    var workMinutes: Int
    var priority: TaskPriority
    /// Flexible, non-focus work longer than the cap. Placement records each piece, not one run.
    var splitsLongWork: Bool
}

enum ScheduleLayout {
    static let relaxationTitle = "Relaxation Time"
    static let sleepTitle = "sleep"

    static func blockMinutes(explicit: Int?, focus: FocusSettings?) -> Int {
        if focus != nil {
            return max(FocusEngine.minimumFocusMinutes, explicit ?? FocusEngine.defaultWindowMinutes)
        }
        return max(5, explicit ?? 30)
    }

    /// Reservation length. A flexible work block over two hours keeps its work minutes and gains a 15-minute break.
    static func clockSpan(explicit: Int?, focus: FocusSettings?, fixed: Bool, title: String) -> Int {
        let work = blockMinutes(explicit: explicit, focus: focus)
        guard focus == nil, !fixed, FocusEngine.countsAsWork(title) else { return work }
        return work + FocusEngine.breakPadding(workMinutes: work)
    }

    static func requests(from data: AppData, date: String) -> [ScheduleRequest] {
        var items: [ScheduleRequest] = []
        for habit in data.habits where matchesSchedule(
            repeat: habit.repeat,
            date: date,
            weekdayTarget: habit.repeatWeekday,
            weekdays: habit.repeatWeekdays,
            dueDate: nil
        ) {
            items.append(request(
                id: "routine|\(habit.id)",
                title: habit.name,
                time: habit.time,
                period: habit.resolvedPeriod,
                explicit: habit.durationMinutes,
                focus: habit.focusSettings,
                priority: habit.priority
            ))
        }
        for activity in data.activities where !DayPlanEngine.isPlanGenerated(activity) && activity.bucket != "someday" && matchesSchedule(
            repeat: activity.repeat,
            date: date,
            weekdayTarget: activity.repeatWeekday,
            weekdays: activity.repeatWeekdays,
            dueDate: activity.dueDate
        ) {
            items.append(request(
                id: "activity|\(activity.id)",
                title: activity.title,
                time: activity.time,
                period: activity.resolvedPeriod,
                explicit: activity.durationMinutes,
                focus: activity.focusSettings,
                priority: activity.priority
            ))
        }
        return items
    }

    private static func request(
        id: String,
        title: String,
        time: String?,
        period: DayPeriod,
        explicit: Int?,
        focus: FocusSettings?,
        priority: TaskPriority
    ) -> ScheduleRequest {
        let fixed = minutesFromClock(time) != nil
        let work = blockMinutes(explicit: explicit, focus: focus)
        return ScheduleRequest(
            id: id,
            title: title,
            time: time,
            period: period,
            durationMinutes: clockSpan(explicit: explicit, focus: focus, fixed: fixed, title: title),
            workMinutes: work,
            priority: priority,
            splitsLongWork: focus == nil && !fixed && FocusEngine.countsAsWork(title) && work > FocusEngine.workCapMinutes
        )
    }

    static func eventBusy(_ events: [CalendarEvent], date: String) -> [(Int, Int)] {
        events.compactMap { event in
            guard event.localDayKey == date, !event.allDay else { return nil }
            guard let start = event.startMinutes else { return nil }
            let end = event.endMinutes ?? (start + (event.durationMinutes ?? 30))
            return (start, max(start + 15, end))
        }
    }

    static func planBusy(_ plan: AppliedDayPlan?) -> [(Int, Int)] {
        (plan?.blocks ?? []).compactMap { block in
            guard let start = minutesFromClock(block.time) else { return nil }
            return (start, start + max(1, block.minutes))
        }
    }

    /// Generated deep-work and goal blocks already on a saved plan. Flexible items leave them a real break.
    static func generatedWork(_ plan: AppliedDayPlan?) -> [(Int, Int)] {
        (plan?.blocks ?? []).compactMap { block in
            guard FocusEngine.isGeneratedWorkTitle(block.title), let start = minutesFromClock(block.time) else { return nil }
            return (start, start + max(1, block.minutes))
        }
    }

    /// Places every request on the clock. Period-only items land inside morning, afternoon, or evening.
    static func placedStarts(
        _ requests: [ScheduleRequest],
        extraBusy: [(Int, Int)] = [],
        workRuns: [(Int, Int)] = []
    ) -> [String: Int] {
        var busy = extraBusy
        var placed: [String: Int] = [:]
        var openWork = workRuns

        func take(_ item: ScheduleRequest, start: Int) {
            placed[item.id] = start
            busy.append((start, start + max(1, item.durationMinutes)))
            let fixed = minutesFromClock(item.time) != nil
            guard !fixed, FocusEngine.countsAsWork(item.title) else { return }
            if item.splitsLongWork {
                for segment in FocusEngine.workSegments(workMinutes: item.workMinutes) {
                    openWork.append((start + segment.offset, start + segment.offset + segment.minutes))
                }
            } else {
                openWork.append((start, start + max(1, item.workMinutes)))
            }
        }

        let fixed = requests.filter { minutesFromClock($0.time) != nil }
        let open = requests.filter { minutesFromClock($0.time) == nil }
        for item in fixed {
            take(item, start: minutesFromClock(item.time)!)
        }

        let anchors = open.filter { isWakeTitle($0.title) || isSleepTitle($0.title) }
        let rest = open.filter { !isWakeTitle($0.title) && !isSleepTitle($0.title) }
        for item in anchors.sorted(by: { isWakeTitle($0.title) && !isWakeTitle($1.title) }) {
            take(item, start: anchorStart(item, busy: busy))
        }

        let wake = requests.compactMap { isWakeTitle($0.title) ? placed[$0.id] : nil }.min()
        let bed = requests.compactMap { isSleepTitle($0.title) ? placed[$0.id] : nil }.max()
        let bounds = awakeBounds(wake: wake, bed: bed)

        let ordered = rest.sorted { lhs, rhs in
            let period = periodRank(lhs.period) - periodRank(rhs.period)
            if period != 0 { return period < 0 }
            let priority = priorityRank(lhs.priority) - priorityRank(rhs.priority)
            if priority != 0 { return priority < 0 }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        for item in ordered {
            let window = periodWindow(item.period, awake: bounds)
            var start = placeStart(
                window: window,
                duration: item.durationMinutes,
                busy: busy,
                hardEnd: bounds.end
            )
            if FocusEngine.countsAsWork(item.title), minutesFromClock(item.time) == nil {
                start = separatedOpenWork(
                    start,
                    work: item.workMinutes,
                    span: item.durationMinutes,
                    runs: openWork,
                    busy: busy
                )
            }
            take(item, start: start)
        }
        return placed
    }

    /// Shift planner-placed work so it does not extend a flexible or generated run past two hours.
    private static func separatedOpenWork(
        _ start: Int,
        work: Int,
        span: Int,
        runs: [(Int, Int)],
        busy: [(Int, Int)]
    ) -> Int {
        var cursor = start
        for _ in 0 ..< 8 {
            guard let run = openRun(endingAtOrBefore: cursor, work: runs) else { return cursor }
            let gap = cursor - run.1
            if gap >= FocusEngine.minimumBreakMinutes || run.1 - run.0 + work <= FocusEngine.workCapMinutes {
                return cursor
            }
            let shifted = run.1 + FocusEngine.minimumBreakMinutes
            guard let next = firstOpening(start: shifted, end: 24 * 60, duration: max(1, span), busy: busy), next != cursor else {
                return cursor
            }
            cursor = next
        }
        return cursor
    }

    private static func openRun(endingAtOrBefore start: Int, work: [(Int, Int)]) -> (Int, Int)? {
        var runs: [(Int, Int)] = []
        for span in work.sorted(by: { $0.0 < $1.0 }) {
            if let last = runs.last, span.0 - last.1 < FocusEngine.minimumBreakMinutes {
                runs[runs.count - 1].1 = max(last.1, span.1)
            } else {
                runs.append(span)
            }
        }
        return runs.filter { $0.1 <= start }.max(by: { $0.1 < $1.1 })
    }

    static func fillerItems(around items: [DayItem]) -> [DayItem] {
        let real = items.filter { $0.kind != "sleep" && $0.kind != "relaxation" }
        let anchors = sleepAnchors(in: real)
        let range = coverage(of: real, bed: anchors.bed, wake: anchors.wake)
        return fillSpans(around: real, range: range, bed: anchors.bed, wake: anchors.wake).map { span in
            DayItem(
                id: "filler-\(span.sleep ? "sleep" : "relax")-\(span.start)",
                kind: span.sleep ? "sleep" : "relaxation",
                title: span.sleep ? sleepTitle : relaxationTitle,
                time: clockFromMinutes(span.start),
                location: nil,
                completed: false,
                completable: false,
                durationMinutes: span.minutes
            )
        }
    }

    static func isWakeTitle(_ title: String) -> Bool {
        let text = normalizedTitle(title)
        return text == "wake" || text.contains("wake up")
    }

    static func isSleepTitle(_ title: String) -> Bool {
        let text = normalizedTitle(title)
        return text.contains("go to sleep") || text.contains("go to bed")
    }

    static func isAsleep(_ minute: Int, bed: Int?, wake: Int?) -> Bool {
        switch (bed, wake) {
        case let (bed?, wake?) where bed > wake:
            return minute >= bed || minute < wake
        case let (bed?, wake?) where bed < wake:
            return minute >= bed && minute < wake
        case (nil, let wake?):
            return minute < wake
        case (let bed?, nil):
            return minute >= bed
        default:
            return false
        }
    }

    private static func normalizedTitle(_ title: String) -> String {
        title.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }

    private static func periodRank(_ period: DayPeriod) -> Int {
        switch period {
        case .morning: 0
        case .afternoon: 1
        case .evening: 2
        case .anytime: 3
        }
    }

    private static func priorityRank(_ priority: TaskPriority) -> Int {
        switch priority {
        case .high: 0
        case .medium: 1
        case .low: 2
        }
    }

    private static func awakeBounds(wake: Int?, bed: Int?) -> (start: Int, end: Int) {
        let start = wake ?? (6 * 60)
        let end = bed ?? (22 * 60)
        if end > start + 15 { return (start, end) }
        return (6 * 60, 22 * 60)
    }

    private static func periodWindow(_ period: DayPeriod, awake: (start: Int, end: Int)) -> (Int, Int) {
        let raw: (Int, Int)
        switch period {
        case .morning:
            raw = (awake.start, min(12 * 60, awake.end))
        case .afternoon:
            raw = (max(awake.start, 12 * 60), min(17 * 60, awake.end))
        case .evening:
            raw = (max(awake.start, 17 * 60), awake.end)
        case .anytime:
            raw = (awake.start, awake.end)
        }
        if raw.1 - raw.0 >= 15 { return raw }
        return (awake.start, awake.end)
    }

    private static func placeStart(window: (Int, Int), duration: Int, busy: [(Int, Int)], hardEnd: Int) -> Int {
        let duration = max(1, duration)
        if window.1 > window.0, let found = firstOpening(start: window.0, end: window.1, duration: duration, busy: busy) {
            return found
        }
        let limit = max(hardEnd, window.0 + duration)
        if let found = firstOpening(start: window.0, end: limit, duration: duration, busy: busy) {
            return found
        }
        return window.0
    }

    private static func anchorStart(_ item: ScheduleRequest, busy: [(Int, Int)]) -> Int {
        let duration = max(1, item.durationMinutes)
        if isWakeTitle(item.title) {
            let preferred = 7 * 60
            if !overlaps(preferred, duration, busy) { return preferred }
            return firstOpening(start: 5 * 60, end: 12 * 60, duration: duration, busy: busy) ?? preferred
        }
        let preferred = 22 * 60 + 30
        if !overlaps(preferred, duration, busy) { return preferred }
        var cursor = preferred - 15
        while cursor >= 17 * 60 {
            if !overlaps(cursor, duration, busy) { return cursor }
            cursor -= 15
        }
        return firstOpening(start: 17 * 60, end: 24 * 60, duration: duration, busy: busy) ?? preferred
    }

    private static func firstOpening(start: Int, end: Int, duration: Int, busy: [(Int, Int)]) -> Int? {
        let duration = max(1, duration)
        guard end > start else { return nil }
        if end - start < duration {
            if overlaps(start, duration, busy) { return nil }
            return start
        }
        var cursor = start
        let latest = end - duration
        while cursor <= latest {
            if let hit = busy.filter({ cursor < $0.1 && cursor + duration > $0.0 }).map(\.1).max() {
                let next = max(cursor + 1, hit)
                if next <= cursor { return nil }
                cursor = next
                continue
            }
            return cursor
        }
        return nil
    }

    private static func overlaps(_ start: Int, _ duration: Int, _ busy: [(Int, Int)]) -> Bool {
        let end = start + max(1, duration)
        return busy.contains { start < $0.1 && end > $0.0 }
    }

    private static func sleepAnchors(in items: [DayItem]) -> (bed: Int?, wake: Int?) {
        var bed: Int?
        var wake: Int?
        for item in items {
            guard let start = minutesFromClock(item.time) else { continue }
            if isWakeTitle(item.title) {
                wake = min(wake ?? start, start)
            }
            if isSleepTitle(item.title) {
                bed = max(bed ?? start, start)
            }
        }
        return (bed, wake)
    }

    private static func coverage(of items: [DayItem], bed: Int?, wake: Int?) -> (start: Int, end: Int) {
        var start = 6 * 60
        var end = 22 * 60
        for item in items {
            guard let itemStart = minutesFromClock(item.time) else { continue }
            let itemEnd = itemStart + max(1, item.durationMinutes ?? 30)
            start = min(start, (itemStart / 60) * 60)
            end = max(end, ((min(itemEnd, 24 * 60) + 59) / 60) * 60)
        }
        if wake != nil { start = 0 }
        if bed != nil { end = 24 * 60 }
        end = min(24 * 60, max(end, start + 60))
        return (start, end)
    }

    private struct Span {
        var start: Int
        var minutes: Int
        var sleep: Bool
    }

    private static func fillSpans(around items: [DayItem], range: (start: Int, end: Int), bed: Int?, wake: Int?) -> [Span] {
        let occupied = occupiedSpans(items, range: range)
        var gaps: [(Int, Int)] = []
        var cursor = range.start
        for span in occupied {
            if span.0 > cursor { gaps.append((cursor, span.0)) }
            cursor = max(cursor, span.1)
        }
        if cursor < range.end { gaps.append((cursor, range.end)) }

        var spans: [Span] = []
        for gap in gaps where gap.1 - gap.0 >= 1 {
            var minute = gap.0
            while minute < gap.1 {
                let asleep = isAsleep(minute, bed: bed, wake: wake)
                var next = minute + 1
                while next < gap.1 && isAsleep(next, bed: bed, wake: wake) == asleep {
                    next += 1
                }
                spans.append(Span(start: minute, minutes: next - minute, sleep: asleep))
                minute = next
            }
        }
        return spans
    }

    private static func occupiedSpans(_ items: [DayItem], range: (start: Int, end: Int)) -> [(Int, Int)] {
        var spans: [(Int, Int)] = []
        for item in items {
            guard let start = minutesFromClock(item.time) else { continue }
            let end = min(range.end, start + max(1, item.durationMinutes ?? 30))
            let clippedStart = max(start, range.start)
            guard end > clippedStart else { continue }
            spans.append((clippedStart, end))
        }
        spans.sort { $0.0 < $1.0 }
        var merged: [(Int, Int)] = []
        for span in spans {
            if let last = merged.last, span.0 <= last.1 {
                merged[merged.count - 1].1 = max(last.1, span.1)
            } else {
                merged.append(span)
            }
        }
        return merged
    }
}
