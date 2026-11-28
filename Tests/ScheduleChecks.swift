import Foundation

let day = "2026-10-01"
var failures: [String] = []

func fail(_ message: String) {
    failures.append(message)
}

func habit(
    _ id: String,
    _ name: String,
    time: String? = nil,
    period: String? = nil,
    minutes: Int? = 30,
    priority: TaskPriority = .medium,
    note: String? = nil
) -> Habit {
    Habit(
        id: id,
        name: name,
        type: .positive,
        note: note,
        repeat: .daily,
        repeatWeekday: nil,
        repeatWeekdays: [],
        time: time,
        durationMinutes: minutes,
        period: period,
        location: nil,
        createdAt: nil,
        priority: priority
    )
}

func activity(
    _ id: String,
    _ title: String,
    period: String?,
    bucket: String = "scheduled",
    minutes: Int? = 30
) -> ActivityItem {
    ActivityItem(
        id: id,
        title: title,
        note: nil,
        dueDate: day,
        repeat: .none,
        repeatWeekday: nil,
        repeatWeekdays: [],
        time: nil,
        durationMinutes: minutes,
        period: period,
        location: nil,
        bucket: bucket,
        createdAt: day
    )
}

func items(_ habits: [Habit], activities: [ActivityItem] = []) -> [DayItem] {
    var data = AppData()
    data.habits = habits
    data.activities = activities
    return buildMyDayItems(from: data, date: day)
}

func span(_ item: DayItem) -> (Int, Int)? {
    guard let start = minutesFromClock(item.time) else { return nil }
    return (start, start + (item.durationMinutes ?? 0))
}

func dump(_ rows: [DayItem]) -> String {
    rows.map { item in
        let clock = item.time ?? "—"
        let length = item.durationMinutes.map(String.init) ?? "?"
        return "\(clock) \(length)m \(item.title) [\(item.kind)]"
    }.joined(separator: "\n")
}

func assertNoGaps(_ rows: [DayItem], from start: Int, to end: Int, label: String) {
    var cursor = start
    let spans = rows.compactMap(span).sorted { $0.0 < $1.0 }
    for item in spans {
        if item.0 > cursor {
            fail("\(label) gap \(clockFromMinutes(cursor))–\(clockFromMinutes(item.0))\n\(dump(rows))")
            return
        }
        cursor = max(cursor, item.1)
    }
    if cursor < end {
        fail("\(label) gap \(clockFromMinutes(cursor))–\(clockFromMinutes(end))\n\(dump(rows))")
    }
}

func require(_ rows: [DayItem], title: String, at minute: Int, minutes: Int, label: String) {
    guard let match = rows.first(where: { $0.title == title && minutesFromClock($0.time) == minute && $0.durationMinutes == minutes }) else {
        fail("\(label) missing \(title) at \(clockFromMinutes(minute)) for \(minutes)m\n\(dump(rows))")
        return
    }
    if title == ScheduleLayout.relaxationTitle || title == ScheduleLayout.sleepTitle {
        if match.completable { fail("\(label) \(title) should not be completable") }
    }
}

func testAfternoonIsPlaced() {
    let rows = items([habit("lift", "Lift", period: "afternoon", minutes: 45)])
    require(rows, title: "Lift", at: 12 * 60, minutes: 45, label: "afternoon")
    require(rows, title: ScheduleLayout.relaxationTitle, at: 6 * 60, minutes: 6 * 60, label: "afternoon open morning")
    require(rows, title: ScheduleLayout.relaxationTitle, at: 12 * 60 + 45, minutes: 22 * 60 - (12 * 60 + 45), label: "afternoon open rest")
    if rows.contains(where: { $0.title == ScheduleLayout.sleepTitle }) {
        fail("afternoon day should not invent sleep")
    }
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "afternoon")
    let progress = dayProgress(from: rows)
    if progress.total != 1 || progress.done != 0 {
        fail("afternoon progress \(progress) should be 0/1")
    }
}

func testSpecificTimeStays() {
    let rows = items([
        habit("call", "Call", time: "15:30", period: "afternoon", minutes: 30),
        habit("lift", "Lift", period: "afternoon", minutes: 45)
    ])
    require(rows, title: "Call", at: 15 * 60 + 30, minutes: 30, label: "fixed")
    require(rows, title: "Lift", at: 12 * 60, minutes: 45, label: "fixed")
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "fixed")
}

func testAfternoonAvoidsBusyBlock() {
    let rows = items([
        habit("block", "Meeting", time: "12:00", minutes: 60),
        habit("walk", "Walk", period: "afternoon", minutes: 30)
    ])
    require(rows, title: "Walk", at: 13 * 60, minutes: 30, label: "busy")
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "busy")
}

func testAfternoonSpillsAfterFullWindow() {
    let rows = items([
        habit("block", "Meeting", time: "12:00", minutes: 300),
        habit("walk", "Walk", period: "afternoon", minutes: 30)
    ])
    require(rows, title: "Walk", at: 17 * 60 + 15, minutes: 30, label: "spill")
    if !rows.contains(where: { $0.kind == "break" && minutesFromClock($0.time) == 17 * 60 }) {
        fail("walk should follow a break after the long meeting\n\(dump(rows))")
    }
}

func testPriorityOrdersAfternoon() {
    let rows = items([
        habit("later", "Later", period: "afternoon", minutes: 60, priority: .low),
        habit("now", "Important", period: "afternoon", minutes: 60, priority: .high)
    ])
    require(rows, title: "Important", at: 12 * 60, minutes: 60, label: "priority")
    require(rows, title: "Later", at: 13 * 60, minutes: 60, label: "priority")
}

func testSleepAndWakeFill() {
    let rows = items([
        habit("wake", "Wake up", time: "07:00", minutes: 15),
        habit("bed", "Go to sleep", time: "22:30", minutes: 15),
        habit("mail", "Email", time: "09:00", minutes: 30),
        habit("work", "Deep work", period: "afternoon", minutes: 60)
    ])
    require(rows, title: "sleep", at: 0, minutes: 7 * 60, label: "sleep morning")
    require(rows, title: "Wake up", at: 7 * 60, minutes: 15, label: "sleep")
    require(rows, title: ScheduleLayout.relaxationTitle, at: 7 * 60 + 15, minutes: 9 * 60 - (7 * 60 + 15), label: "sleep")
    require(rows, title: "Email", at: 9 * 60, minutes: 30, label: "sleep")
    require(rows, title: "Deep work", at: 12 * 60, minutes: 60, label: "sleep")
    require(rows, title: ScheduleLayout.relaxationTitle, at: 13 * 60, minutes: 22 * 60 + 30 - 13 * 60, label: "sleep evening")
    require(rows, title: "Go to sleep", at: 22 * 60 + 30, minutes: 15, label: "sleep")
    require(rows, title: "sleep", at: 22 * 60 + 45, minutes: 24 * 60 - (22 * 60 + 45), label: "sleep night")
    assertNoGaps(rows, from: 0, to: 24 * 60, label: "full day")
    let progress = dayProgress(from: rows)
    if progress.total != 4 {
        fail("sleep day progress total \(progress.total) expected 4\n\(dump(rows))")
    }
}

func testUntimedSleepAnchors() {
    let rows = items([
        habit("wake", "Wake up", period: "morning", minutes: 15),
        habit("bed", "Go to sleep", period: "evening", minutes: 15),
        habit("read", "Read", period: "evening", minutes: 30),
        habit("lift", "Lift", period: "afternoon", minutes: 45),
        habit("stretch", "Stretch", period: "morning", minutes: 20)
    ])
    require(rows, title: "Wake up", at: 7 * 60, minutes: 15, label: "anchors")
    require(rows, title: "Stretch", at: 7 * 60 + 15, minutes: 20, label: "anchors")
    require(rows, title: "Go to sleep", at: 22 * 60 + 30, minutes: 15, label: "anchors")
    require(rows, title: "Read", at: 17 * 60, minutes: 30, label: "anchors")
    require(rows, title: "Lift", at: 12 * 60, minutes: 45, label: "anchors")
    require(rows, title: "sleep", at: 0, minutes: 7 * 60, label: "anchors")
    assertNoGaps(rows, from: 0, to: 24 * 60, label: "anchors")
}

func testEmptyDayIsRelaxation() {
    let rows = items([])
    require(rows, title: ScheduleLayout.relaxationTitle, at: 6 * 60, minutes: 16 * 60, label: "empty")
    if rows.count != 1 { fail("empty day should be one block\n\(dump(rows))") }
    let progress = dayProgress(from: rows)
    if progress.total != 0 { fail("empty day should not count as habits") }
}

func testAfternoonActivityAndSomeday() {
    let rows = items(
        [],
        activities: [
            activity("errand", "Errand", period: "afternoon"),
            activity("later", "Someday thing", period: "afternoon", bucket: "someday")
        ]
    )
    require(rows, title: "Errand", at: 12 * 60, minutes: 30, label: "activity")
    if rows.contains(where: { $0.title == "Someday thing" }) {
        fail("someday activity was scheduled")
    }
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "activity")
}

func testScheduleRangeFormat() {
    let label = formatScheduleRange(start: "07:00", minutes: 15)
    if label != "7:00 AM–7:15 AM" {
        fail("range formatted as \(label)")
    }
    if formatScheduleRange(start: nil, minutes: 30) != "Anytime" {
        fail("missing clock should read Anytime")
    }
    if formatClockLabel(22 * 60 + 30) != "10:30 PM" {
        fail("evening clock \(formatClockLabel(22 * 60 + 30))")
    }
}

func testAfternoonFocus() {
    let rows = items([
        habit("focus", "Writing", period: "afternoon", minutes: 60, note: FocusSettings.pomodoro.marker)
    ])
    guard let first = rows.filter({ $0.kind == "focus" }).min(by: { ($0.time ?? "") < ($1.time ?? "") }) else {
        fail("focus sprints missing\n\(dump(rows))")
        return
    }
    if minutesFromClock(first.time) != 12 * 60 {
        fail("focus should start at noon, got \(first.time ?? "nil")\n\(dump(rows))")
    }
    if rows.contains(where: { $0.kind == "break" }) {
        fail("60-minute pomodoro should not insert a long break\n\(dump(rows))")
    }
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "focus")
}

func pausesWork(_ item: DayItem) -> Bool {
    switch item.kind {
    case "sleep", "relaxation", "break":
        return true
    case "rest":
        return (item.durationMinutes ?? 0) >= 15
    default:
        return FocusEngine.isRestOverride(item.title) || !FocusEngine.countsAsWork(item.title)
    }
}

func assertContinuousWork(_ rows: [DayItem], label: String) {
    let blocks = rows.sorted { ($0.time ?? "") < ($1.time ?? "") }
    var load = 0
    var previousEnd: Int?
    for block in blocks {
        guard let start = minutesFromClock(block.time) else { continue }
        let minutes = block.durationMinutes ?? 0
        if let previousEnd, start - previousEnd >= 15 {
            load = 0
        }
        if pausesWork(block) {
            if minutes >= 15 { load = 0 }
            previousEnd = start + minutes
            continue
        }
        if block.kind == "rest" {
            load += minutes
            previousEnd = start + minutes
            if load > 120 {
                fail("\(label) work reached \(load) before a 15-minute break\n\(dump(rows))")
                return
            }
            continue
        }
        load += minutes
        if load > 120 {
            fail("\(label) work reached \(load) before a 15-minute break\n\(dump(rows))")
            return
        }
        previousEnd = start + minutes
    }
}

func testLongRoutineBreaksBeforeThreeHours() {
    let rows = items([habit("write", "Writing", period: "afternoon", minutes: 180)])
    assertContinuousWork(rows, label: "long routine")
    if !rows.contains(where: { $0.kind == "break" && ($0.durationMinutes ?? 0) >= 15 }) {
        fail("a 3-hour flexible work block should keep a 15-minute break\n\(dump(rows))")
    }
    let writing = rows.filter { $0.title == "Writing" }.reduce(0) { $0 + ($1.durationMinutes ?? 0) }
    if writing != 180 {
        fail("long routine should keep 180 minutes of work, got \(writing)\n\(dump(rows))")
    }
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "long routine")
}

func testAdjacentFlexibleWorkBreaks() {
    let rows = items([
        habit("a", "Alpha", period: "afternoon", minutes: 90),
        habit("b", "Beta", period: "afternoon", minutes: 90)
    ])
    assertContinuousWork(rows, label: "stacked flexible")
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "stacked flexible")
}

func testHourThenTwoHoursOfBusinessBreaks() {
    let rows = items([
        habit("left", "Work", time: "13:00", minutes: 60),
        habit("biz", "Working on business", period: "afternoon", minutes: 120)
    ])
    require(rows, title: "Work", at: 13 * 60, minutes: 60, label: "hour stays")
    if rows.contains(where: { $0.title == "Working on business" && minutesFromClock($0.time) == 14 * 60 }) {
        fail("business starts flush against the hour\n\(dump(rows))")
    }
    assertContinuousWork(rows, label: "hour then business")
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "hour then business")
}

func testHourSqueezedBeforeBusinessBreaks() {
    let rows = items([
        habit("meet", "Meeting", time: "12:00", minutes: 60),
        habit("left", "Work", period: "afternoon", minutes: 60),
        habit("biz", "Working on business", time: "14:00", minutes: 120)
    ])
    assertContinuousWork(rows, label: "squeezed hour")
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "squeezed hour")
    require(rows, title: "Working on business", at: 14 * 60, minutes: 120, label: "business stays")
}

func testFixedClocksStayStacked() {
    let rows = items([
        habit("left", "Work", time: "13:00", minutes: 60),
        habit("biz", "Working on business", time: "14:00", minutes: 120)
    ])
    require(rows, title: "Work", at: 13 * 60, minutes: 60, label: "both fixed")
    require(rows, title: "Working on business", at: 14 * 60, minutes: 120, label: "both fixed")
}

func testFixedLongBlockStaysWhole() {
    let rows = items([habit("office", "Office", time: "09:00", minutes: 180)])
    require(rows, title: "Office", at: 9 * 60, minutes: 180, label: "fixed long")
}

func testCollapsedFocusShowsTheBreak() {
    let rows = items([
        habit("focus", "Writing", period: "afternoon", minutes: 180, note: FocusSettings.pomodoro.marker)
    ])
    let collapsed = collapsedScheduleItems(rows)
    if !collapsed.contains(where: { $0.kind == "break" && ($0.durationMinutes ?? 0) >= 15 }) {
        fail("collapsed schedule hid the long focus break\n\(dump(collapsed))")
    }
    assertContinuousWork(collapsed, label: "collapsed focus")
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "collapsed source")
}

func testLongFocusInsertsBreak() {
    let rows = items([
        habit("focus", "Writing", period: "afternoon", minutes: 180, note: FocusSettings.pomodoro.marker)
    ])
    let blocks = rows
        .filter { $0.kind == "focus" || $0.kind == "rest" || $0.kind == "break" }
        .sorted { ($0.time ?? "") < ($1.time ?? "") }
    var load = 0
    var sawLongBreak = false
    for block in blocks {
        let minutes = block.durationMinutes ?? 0
        if block.kind == "break" || (block.kind == "rest" && minutes >= 15) {
            if minutes >= 15 { sawLongBreak = true }
            load = 0
            continue
        }
        load += minutes
        if load > 120 {
            fail("focus plus short rest reached \(load) before a long break\n\(dump(rows))")
            return
        }
    }
    if !sawLongBreak {
        fail("pomodoro longer than 120 minutes should insert a long break\n\(dump(rows))")
    }
    assertNoGaps(rows, from: 6 * 60, to: 22 * 60, label: "long focus")
}

func testLinkedGoalSkipsExtraBlock() async {
    var data = AppData()
    data.goals = [Goal(id: "piano", title: "Piano", currentValue: 0, targetValue: nil, completed: false)]
    var routine = habit("practice", "Practice", time: "09:00", minutes: 30)
    routine.goalId = "piano"
    data.habits = [routine]
    let plan = await DayPlanEngine.build(intensity: "ambitious", date: day, data: data, events: [], health: nil)
    if plan.blocks.contains(where: { $0.title.hasPrefix("Work on ") || $0.title.hasPrefix("More time on ") }) {
        fail("linked routine should cover the goal\n\(plan.blocks.map(\.title).joined(separator: ", "))")
    }
}

func testUncoveredGoalGetsOneBlock() async {
    var data = AppData()
    data.goals = [Goal(id: "piano", title: "Piano", currentValue: 0, targetValue: nil, completed: false)]
    var later = activity("later", "Piano", period: "afternoon", bucket: "someday")
    later.goalId = "piano"
    data.activities = [later]
    let plan = await DayPlanEngine.build(intensity: "balanced", date: day, data: data, events: [], health: nil)
    let goals = plan.blocks.filter { $0.title.hasPrefix("Work on ") || $0.title.hasPrefix("More time on ") }
    if goals.map(\.title) != ["Work on Piano"] {
        fail("uncovered goal should get one Work on block, got \(goals.map(\.title))")
    }
}

func testGoalBlockSeparatesFromLongWork() async {
    var data = AppData()
    data.goals = [Goal(id: "piano", title: "Piano", currentValue: 0, targetValue: nil, completed: false)]
    data.habits = [habit("writing", "Writing", time: "16:00", minutes: 120)]
    let plan = await DayPlanEngine.build(intensity: "balanced", date: day, data: data, events: [], health: nil)
    guard let block = plan.blocks.first(where: { $0.title == "Work on Piano" }) else {
        fail("missing Work on Piano\n\(plan.blocks.map { "\($0.time) \($0.title)" }.joined(separator: "\n"))")
        return
    }
    let start = minutesFromClock(block.time) ?? -1
    let workEnd = 18 * 60
    if start >= workEnd, start - workEnd < 15 {
        fail("goal block sits flush against two hours of work at \(block.time)")
    }
}

func testStakeSkipsWorkoutOffDays() {
    let days = [1, 2, 3, 5, 6]
    let start = "2026-11-26"
    if stakeIsDue(on: start, startsOn: start, pattern: .custom, weekdayTarget: 1, weekdays: days) {
        fail("thursday is a workout off day and should not carry the stake target")
    }
    if !stakeIsDue(on: "2026-11-27", startsOn: start, pattern: .custom, weekdayTarget: 1, weekdays: days) {
        fail("friday should carry the workout stake")
    }
    if stakeIsDue(on: "2026-11-29", startsOn: start, pattern: .custom, weekdayTarget: 1, weekdays: days) {
        fail("sunday should stay off")
    }
    if stakeIsDue(on: "2026-11-25", startsOn: start, pattern: .custom, weekdayTarget: 1, weekdays: days) {
        fail("a stake should not count before it starts")
    }
}

func testDeepWorkDoesNotRunIntoLaterWork() async {
    var data = AppData()
    data.habits = [habit("office", "Office", time: "17:00", minutes: 120)]
    let plan = await DayPlanEngine.build(intensity: "balanced", date: day, data: data, events: [], health: nil)
    guard let block = plan.blocks.first(where: { $0.title == "Deep work" }) else {
        fail("missing Deep work\n\(plan.blocks.map { "\($0.time) \($0.minutes)m \($0.title)" }.joined(separator: "\n"))")
        return
    }
    let start = minutesFromClock(block.time) ?? -1
    let end = start + block.minutes
    let office = 17 * 60
    let officeEnd = office + 120
    let gap = start >= officeEnd ? start - officeEnd : (end <= office ? office - end : 0)
    if gap < 15 {
        fail("deep work runs into the 17:00 office block at \(block.time) for \(block.minutes)m")
    }
    let rows = buildMyDayItems(from: data, date: day, plan: plan)
    assertContinuousWork(rows, label: "deep work before office")
}

@main
struct ScheduleCheckMain {
    static func main() async {
        testAfternoonIsPlaced()
        testSpecificTimeStays()
        testAfternoonAvoidsBusyBlock()
        testAfternoonSpillsAfterFullWindow()
        testPriorityOrdersAfternoon()
        testSleepAndWakeFill()
        testUntimedSleepAnchors()
        testEmptyDayIsRelaxation()
        testAfternoonActivityAndSomeday()
        testScheduleRangeFormat()
        testAfternoonFocus()
        testLongFocusInsertsBreak()
        testLongRoutineBreaksBeforeThreeHours()
        testAdjacentFlexibleWorkBreaks()
        testHourThenTwoHoursOfBusinessBreaks()
        testHourSqueezedBeforeBusinessBreaks()
        testFixedClocksStayStacked()
        testFixedLongBlockStaysWhole()
        testStakeSkipsWorkoutOffDays()
        testCollapsedFocusShowsTheBreak()
        await testLinkedGoalSkipsExtraBlock()
        await testUncoveredGoalGetsOneBlock()
        await testGoalBlockSeparatesFromLongWork()
        await testDeepWorkDoesNotRunIntoLaterWork()

        if failures.isEmpty {
            print("schedule checks passed")
        } else {
            print("\(failures.count) schedule check(s) failed")
            for failure in failures {
                print("---")
                print(failure)
            }
            exit(1)
        }
    }
}
