import SwiftUI

struct DayTimelineView: View {
    var date: String
    var items: [DayItem]
    var events: [CalendarEvent]
    var onToggle: (DayItem) -> Void

    private let gutter: CGFloat = 52
    private let pointsPerMinute: CGFloat = 1.7

    var body: some View {
        let timed = laidOut(items)
        if timed.isEmpty {
            EmptyView()
        } else {
            let range = hourRange(timed)
            let height = CGFloat(range.end - range.start) * pointsPerMinute
            TimelineView(.periodic(from: .now, by: 60)) { context in
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        hourGrid(range: range, height: height)
                        ForEach(timed.filter { !$0.item.completable }) { block in
                            timelineBlock(block, range: range, totalWidth: geo.size.width)
                        }
                        ForEach(timed.filter(\.item.completable)) { block in
                            timelineBlock(block, range: range, totalWidth: geo.size.width)
                        }
                        if date == dateKey() {
                            nowLine(at: context.date, range: range)
                        }
                    }
                    .frame(width: geo.size.width, height: height, alignment: .top)
                }
            }
            .frame(height: height)
            .padding(.trailing, 16)
        }
    }

    private func hourGrid(range: (start: Int, end: Int), height: CGFloat) -> some View {
        let hours = Array(stride(from: (range.start / 60) * 60, to: range.end, by: 60))
        return ZStack(alignment: .topLeading) {
            ForEach(hours, id: \.self) { minute in
                let y = CGFloat(max(0, minute - range.start)) * pointsPerMinute
                HStack(alignment: .top, spacing: 0) {
                    Text(clockFromMinutes(minute))
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.quiet)
                        .frame(width: gutter, alignment: .leading)
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(height: 1)
                }
                .offset(y: y)
            }
        }
        .frame(height: height, alignment: .top)
    }

    @ViewBuilder
    private func timelineBlock(_ block: LaidOutBlock, range: (start: Int, end: Int), totalWidth: CGFloat) -> some View {
        let y = CGFloat(block.start - range.start) * pointsPerMinute
        if block.item.kind == "sleep" {
            let height = max(14, CGFloat(block.end - block.start) * pointsPerMinute - 1)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Theme.ice.opacity(0.16))
                Text("Asleep")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ice)
                    .padding(.leading, gutter + 8)
                    .padding(.top, 6)
            }
            .frame(width: totalWidth, height: height, alignment: .topLeading)
            .position(x: totalWidth / 2, y: y + height / 2)
            .allowsHitTesting(false)
        } else {
            taskBlock(block, y: y, totalWidth: totalWidth)
        }
    }

    private func taskBlock(_ block: LaidOutBlock, y: CGFloat, totalWidth: CGFloat) -> some View {
        let filler = block.item.kind == "relaxation"
        let minimum: CGFloat = block.item.kind == "rest" ? 8 : (filler ? 14 : 22)
        let height = max(minimum, CGFloat(block.end - block.start) * pointsPerMinute - 1)
        let color = tint(block.item)
        let usable = max(0, totalWidth - gutter)
        let width = usable / CGFloat(max(block.columns, 1)) - (block.columns > 1 ? 4 : 0)
        let x = gutter + (usable / CGFloat(max(block.columns, 1))) * CGFloat(block.column)

        let row = HStack(alignment: .top, spacing: 8) {
            Rectangle()
                .fill(color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.item.title)
                    .font(.system(size: block.item.kind == "rest" || filler ? 12 : 13, weight: .medium))
                    .foregroundStyle(block.item.completed ? Theme.faint : Theme.text)
                    .strikethrough(block.item.completed)
                    .lineLimit(2)
                if height >= 28 {
                    Text(blockSubtitle(block.item))
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                }
            }
            .padding(.top, 4)
            .padding(.trailing, 6)
            Spacer(minLength: 0)
            if block.item.completable {
                ZStack {
                    Rectangle()
                        .stroke(block.item.completed ? Theme.lime : Theme.text.opacity(0.35), lineWidth: 1)
                        .background(block.item.completed ? Theme.lime : Color.clear)
                        .frame(width: 16, height: 16)
                    if block.item.completed {
                        Text("✓")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.bg)
                    }
                }
                .padding(.top, 6)
                .padding(.trailing, 6)
            }
        }
        .frame(width: max(36, width), height: height, alignment: .topLeading)
        .background(color.opacity(block.item.completed ? 0.06 : 0.14))
        .contentShape(Rectangle())

        let blockWidth = max(36, width)
        return Group {
            if block.item.completable {
                Button {
                    onToggle(block.item)
                } label: {
                    row
                }
                .buttonStyle(.plain)
            } else {
                row.allowsHitTesting(false)
            }
        }
        .frame(width: blockWidth, height: height, alignment: .topLeading)
        .position(x: x + blockWidth / 2, y: y + height / 2)
        .zIndex(block.item.completable ? 1 : 0)
    }

    @ViewBuilder
    private func nowLine(at date: Date, range: (start: Int, end: Int)) -> some View {
        let minute = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
        if minute >= range.start, minute <= range.end {
            let y = CGFloat(minute - range.start) * pointsPerMinute
            HStack(spacing: 0) {
                Circle()
                    .fill(Theme.lime)
                    .frame(width: 8, height: 8)
                    .offset(x: gutter - 4)
                Rectangle()
                    .fill(Theme.lime)
                    .frame(height: 1)
            }
            .offset(y: y - 4)
            .allowsHitTesting(false)
        }
    }

    private func blockSubtitle(_ item: DayItem) -> String {
        var parts: [String] = []
        switch item.kind {
        case "focus":
            parts.append("Focus")
            if let index = item.sprintIndex, let total = item.sprintTotal {
                parts.append("\(index)/\(total)")
            }
        case "rest": parts.append("Rest")
        case "break": parts.append("Break")
        case "sleep": parts.append("Sleep")
        case "relaxation": parts.append("Open")
        case "calendar": parts.append("Calendar")
        case "activity": parts.append("ToDo")
        case "plan": parts.append("Plan")
        default: parts.append("Routine")
        }
        if let minutes = item.durationMinutes { parts.append("\(minutes)m") }
        if let location = item.location, !location.isEmpty { parts.append(location) }
        return parts.joined(separator: " · ").uppercased()
    }

    private func tint(_ item: DayItem) -> Color {
        switch item.kind {
        case "sleep", "break": return Theme.ice
        case "rest", "relaxation": return Theme.amber
        case "plan": return isGoalWorkTitle(item.title) ? Theme.lime : Theme.amber
        case "focus": return Theme.lime
        case "activity": return item.goalId == nil ? Theme.text.opacity(0.7) : Theme.lime
        case "calendar":
            return Color(hex: events.first { $0.id == item.id }?.backgroundColor) ?? Theme.ice
        default: return Theme.lime
        }
    }

    private func isGoalWorkTitle(_ title: String) -> Bool {
        let name = title.lowercased()
        return name == "deep work"
            || name == "work on"
            || name.hasPrefix("work on ")
            || name == "more time on"
            || name.hasPrefix("more time on ")
    }

    private func hourRange(_ blocks: [LaidOutBlock]) -> (start: Int, end: Int) {
        let minStart = blocks.map(\.start).min() ?? 6 * 60
        let maxEnd = blocks.map(\.end).max() ?? 22 * 60
        let start = min(6 * 60, (minStart / 60) * 60)
        let end = max(22 * 60, ((maxEnd + 59) / 60) * 60)
        return (start, max(start + 60, end))
    }

    private func laidOut(_ items: [DayItem]) -> [LaidOutBlock] {
        let raw: [LaidOutBlock] = items.compactMap { item in
            guard let start = minutesFromClock(item.time) else { return nil }
            let floor = item.kind == "rest" ? 3 : (item.kind == "sleep" || item.kind == "relaxation" ? 1 : 10)
            let minutes = max(floor, item.durationMinutes ?? 30)
            return LaidOutBlock(item: item, start: start, end: start + minutes, column: 0, columns: 1)
        }
        .sorted { $0.start < $1.start || ($0.start == $1.start && $0.end > $1.end) }

        var placed: [LaidOutBlock] = []
        var active: [LaidOutBlock] = []
        for var block in raw {
            active.removeAll { $0.end <= block.start }
            let used = Set(active.map(\.column))
            var column = 0
            while used.contains(column) { column += 1 }
            block.column = column
            active.append(block)
            placed.append(block)
        }

        var result: [LaidOutBlock] = []
        var index = 0
        while index < placed.count {
            var cluster = [placed[index]]
            var clusterEnd = placed[index].end
            var next = index + 1
            while next < placed.count, placed[next].start < clusterEnd {
                cluster.append(placed[next])
                clusterEnd = max(clusterEnd, placed[next].end)
                next += 1
            }
            let columns = max(1, (cluster.map(\.column).max() ?? 0) + 1)
            for block in cluster {
                var nextBlock = block
                nextBlock.columns = columns
                result.append(nextBlock)
            }
            index = next
        }
        return result
    }
}

private struct LaidOutBlock: Identifiable {
    var item: DayItem
    var start: Int
    var end: Int
    var column: Int
    var columns: Int
    var id: String { item.id }
}
