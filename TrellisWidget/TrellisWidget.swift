import SwiftUI
import WidgetKit

struct GuardianEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot?
}

struct GuardianProvider: TimelineProvider {
    func placeholder(in context: Context) -> GuardianEntry {
        GuardianEntry(date: .now, snapshot: GuardianSample.snapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (GuardianEntry) -> Void) {
        let stored = WidgetSnapshotStore.load()
        completion(GuardianEntry(date: .now, snapshot: stored ?? GuardianSample.snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GuardianEntry>) -> Void) {
        completion(GuardianTimeline.make())
    }
}

private enum GuardianTimeline {
    static func make() -> Timeline<GuardianEntry> {
        let snapshot = WidgetSnapshotStore.load()
        let now = Date()
        guard let snapshot, snapshot.day == WidgetDay.key(now) else {
            let retry = now.addingTimeInterval(30 * 60)
            return Timeline(entries: [GuardianEntry(date: now, snapshot: snapshot)], policy: .after(retry))
        }
        var dates = [now]
        for row in snapshot.rows {
            for minute in [row.startMinute, row.endMinute].compactMap({ $0 }) {
                guard let date = WidgetDay.date(on: now, minute: minute), date > now.addingTimeInterval(20) else { continue }
                dates.append(date)
            }
        }
        if let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime) {
            dates.append(midnight)
        }
        let entries = dates
            .sorted()
            .uniqued(by: { Int($0.timeIntervalSince1970 / 60) })
            .prefix(24)
            .map { GuardianEntry(date: $0, snapshot: snapshot) }
        return Timeline(entries: Array(entries), policy: .atEnd)
    }
}

enum GuardianModule {
    case board, wallet, spend, streak, commitment, budget
}

struct GuardianBoardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshotStore.kind, provider: GuardianProvider()) { entry in
            GuardianWidgetView(entry: entry, module: .board)
        }
        .configurationDisplayName("Guardian")
        .description("Readiness, the next block, and today’s queue.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
        .contentMarginsDisabled()
    }
}

struct ColdWalletWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GuardianWallet", provider: GuardianProvider()) { entry in
            GuardianWidgetView(entry: entry, module: .wallet)
        }
        .configurationDisplayName("Cold Wallet")
        .description("Stake locked in escrow, and how long it stays locked.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct LeftToSpendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GuardianSpend", provider: GuardianProvider()) { entry in
            GuardianWidgetView(entry: entry, module: .spend)
        }
        .configurationDisplayName("Left to Spend")
        .description("How far this period is through the cap.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct ProtocolWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GuardianProtocol", provider: GuardianProvider()) { entry in
            GuardianWidgetView(entry: entry, module: .streak)
        }
        .configurationDisplayName("Protocol")
        .description("Streak and how many days this week are closed.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct CommitmentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GuardianCommitment", provider: GuardianProvider()) { entry in
            GuardianWidgetView(entry: entry, module: .commitment)
        }
        .configurationDisplayName("Commitment")
        .description("The open goal, its progress, and the stake clock.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct BudgetTelemetryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GuardianBudget", provider: GuardianProvider()) { entry in
            GuardianWidgetView(entry: entry, module: .budget)
        }
        .configurationDisplayName("Budget")
        .description("Spend against the cap, split by category.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

@main
struct TrellisWidgetBundle: WidgetBundle {
    var body: some Widget {
        GuardianBoardWidget()
        ColdWalletWidget()
        LeftToSpendWidget()
        ProtocolWidget()
        CommitmentWidget()
        BudgetTelemetryWidget()
    }
}

struct GuardianWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: GuardianEntry
    var module: GuardianModule

    private var fresh: WidgetSnapshot? {
        guard let snapshot = entry.snapshot, snapshot.day == WidgetDay.key(entry.date) else { return nil }
        return snapshot
    }

    var body: some View {
        face
            .padding(accessory ? 0 : 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .widgetURL(link)
            .containerBackground(for: .widget) {
                if accessory {
                    AccessoryWidgetBackground()
                } else {
                    Theme.bgRaised
                }
            }
    }

    private var alignment: Alignment {
        switch family {
        case .accessoryCircular: .center
        default: .topLeading
        }
    }

    private var accessory: Bool {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        default: false
        }
    }

    @ViewBuilder
    private var face: some View {
        switch (module, family) {
        case (.wallet, _):
            WalletFace(stake: fresh?.stake)
        case (.spend, _):
            SpendFace(spend: fresh?.spend)
        case (.streak, .accessoryCircular):
            StreakGauge(snapshot: fresh)
        case (.streak, _):
            ProtocolFace(snapshot: fresh)
        case (.commitment, _):
            CommitmentFace(commitment: fresh?.commitment)
        case (.budget, _):
            BudgetFace(snapshot: fresh)
        case (_, .systemMedium):
            NextFace(rows: fresh?.visibleRows(at: entry.date, limit: 4) ?? [])
        case (_, .systemLarge):
            QueueFace(snapshot: fresh, rows: fresh?.visibleRows(at: entry.date, limit: 8) ?? [])
        case (_, .accessoryCircular):
            ReadyGauge(snapshot: fresh)
        case (_, .accessoryRectangular):
            LockTile(snapshot: fresh)
        case (_, .accessoryInline):
            Text(inlineLine)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
        default:
            ReadinessFace(snapshot: fresh)
        }
    }

    private var link: URL {
        let tab: String
        switch module {
        case .wallet, .commitment, .streak:
            tab = "habits"
        case .spend, .budget:
            tab = "finance"
        case .board:
            switch family {
            case .systemMedium, .systemLarge, .accessoryRectangular:
                tab = "habits"
            case .systemSmall, .accessoryCircular, .accessoryInline:
                tab = "home"
            default:
                tab = "home"
            }
        }
        return URL(string: "guardianangel://tab/\(tab)")!
    }

    private var inlineLine: String {
        guard let snapshot = fresh else { return "Guardian" }
        if let score = snapshot.score { return "\(score) ready" }
        return "No read"
    }
}

private struct ReadinessFace: View {
    var snapshot: WidgetSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KickerRow(title: "Readiness", pip: WidgetTone.color(snapshot?.readinessTone ?? "muted"))
            Spacer(minLength: 4)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(snapshot?.score.map(String.init) ?? "—")
                    .font(.system(size: 36, weight: .bold))
                    .tracking(-1)
                    .foregroundStyle(Theme.text)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .widgetAccentable()
                Text("/100")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 6)
            SegmentBar(filled: snapshot?.readinessSegments ?? 0, color: WidgetTone.color(snapshot?.readinessTone ?? "muted"))
            StatusBadge(text: snapshot?.readinessBadge ?? "OPEN", color: WidgetTone.color(snapshot?.readinessTone ?? "muted"))
                .padding(.top, 8)
        }
    }
}

private struct WalletFace: View {
    var stake: WidgetStake?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Cold Wallet")
                    .font(WidgetType.kicker)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                Image(systemName: stake?.locked == true ? "lock.fill" : "lock.open")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(stake?.locked == true ? Theme.amber : Theme.dim)
                    .widgetAccentable()
            }
            Spacer(minLength: 4)
            Text(stake?.amount ?? "—")
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .widgetAccentable()
            StatusBadge(text: badge, color: stake?.locked == true ? Theme.amber : Theme.dim)
                .padding(.top, 6)
            Spacer(minLength: 6)
            HStack {
                Text(footer)
                    .font(WidgetType.kicker)
                    .tracking(1.1)
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: 0)
                Circle()
                    .fill(stake?.locked == true ? Theme.amber : Theme.dim)
                    .frame(width: 6, height: 6)
                    .widgetAccentable()
            }
        }
    }

    private var badge: String {
        guard let stake else { return "NO LOCK" }
        guard stake.locked else { return "OPEN" }
        guard let days = stake.daysLeft else { return "LOCKED" }
        return "\(days)D REMAINING"
    }

    private var footer: String {
        guard let stake else { return "OPEN A STAKE" }
        return stake.locked ? "ACH LOCKED" : "UNLOCKED"
    }
}

private struct SpendFace: View {
    var spend: WidgetSpend?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KickerRow(title: "Left to Spend", pip: color)
            Spacer(minLength: 4)
            Text(headline)
                .font(.system(size: 36, weight: .bold))
                .tracking(-1)
                .foregroundStyle(color)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .widgetAccentable()
            StatusBadge(text: badge, color: color)
                .padding(.top, 6)
            Spacer(minLength: 6)
            Text(footer)
                .font(WidgetType.kicker)
                .tracking(1.1)
                .foregroundStyle(color.opacity(0.85))
        }
    }

    private var headline: String {
        guard let spend else { return "—" }
        return spend.hasCap ? "\(spend.percent)%" : spend.spent
    }

    private var badge: String {
        guard let spend else { return "OPEN" }
        if !spend.hasCap { return "OPEN" }
        if spend.over { return "▲ ALERT" }
        if spend.watch { return "● WATCH" }
        return "● ON PACE"
    }

    private var footer: String {
        guard let spend else { return "NO CAP" }
        if !spend.hasCap { return "NO CAP" }
        return spend.over ? "OVER CAP" : "OF CAP"
    }

    private var color: Color {
        guard let spend else { return Theme.dim }
        if spend.over { return Theme.coral }
        if spend.watch { return Theme.amber }
        return Theme.lime
    }
}

private struct ProtocolFace: View {
    var snapshot: WidgetSnapshot?

    var body: some View {
        let done = snapshot?.cycleDone ?? 0
        let total = snapshot?.cycleTotal ?? 7
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Protocol")
                    .font(WidgetType.kicker)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                Image(systemName: "flame.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.lime)
                    .widgetAccentable()
            }
            Spacer(minLength: 4)
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(snapshot == nil ? "—" : "\(snapshot?.streak ?? 0)D")
                    .font(.system(size: 36, weight: .bold))
                    .tracking(-1)
                    .foregroundStyle(Theme.lime)
                    .widgetAccentable()
                Text("STREAK")
                    .font(WidgetType.kicker)
                    .tracking(1.1)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 6)
            Meter(ratio: total == 0 ? 0 : Double(done) / Double(total))
            Text("\(done)/\(total) CYCLE")
                .font(WidgetType.kicker)
                .tracking(1.1)
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)
        }
    }
}

private struct CommitmentFace: View {
    var commitment: WidgetCommitment?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Target Commitment")
                    .font(WidgetType.kicker)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Text(progress)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .tracking(0.4)
                    .foregroundStyle(Theme.lime)
                    .lineLimit(1)
            }
            Text(commitment?.title ?? "No commitment")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            SegmentBar(filled: filled, total: 10, color: Theme.lime)
            HStack(alignment: .center, spacing: 8) {
                Text(commitment?.target ?? "Lock a stake on a goal")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let days = commitment?.daysLeft {
                    StatusBadge(text: "\(days)D LEFT", color: Theme.amber)
                }
            }
        }
    }

    private var ratio: Double {
        guard let commitment, commitment.total > 0 else { return 0 }
        return Double(commitment.done) / Double(commitment.total)
    }

    private var filled: Int {
        min(10, max(0, Int((ratio * 10).rounded())))
    }

    private var progress: String {
        guard let commitment, commitment.total > 0 else { return "—" }
        let percent = Int((ratio * 100).rounded())
        let unit = commitment.total == 7 ? " DAYS" : ""
        return "\(commitment.done)/\(commitment.total)\(unit) (\(percent)%)"
    }
}

private struct NextFace: View {
    var rows: [WidgetScheduleRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Next Execution")
                    .font(WidgetType.kicker)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                Image(systemName: "clock")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
            if rows.isEmpty {
                Text("Nothing queued")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text("The day is clear")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            } else {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(index == 0 ? Theme.lime : Theme.dim)
                            .frame(width: 6, height: 6)
                            .widgetAccentable(index == 0)
                        Text(line(row))
                            .font(.system(size: index == 0 ? 13 : 12))
                            .foregroundStyle(index == 0 ? Theme.text : Theme.muted)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, index == 0 ? 5 : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        if index == 0 {
                            RoundedRectangle(cornerRadius: 6).fill(Theme.text.opacity(0.06))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func line(_ row: WidgetScheduleRow) -> String {
        var text = "\(row.time) · \(row.title)"
        if let minutes = row.durationMinutes, minutes > 0 {
            text += " (\(minutes)m)"
        }
        return text
    }
}

private struct QueueFace: View {
    var snapshot: WidgetSnapshot?
    var rows: [WidgetScheduleRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Todo // Execution Queue")
                    .font(WidgetType.kicker)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let snapshot, snapshot.habitsTotal > 0 {
                    StatusBadge(
                        text: "\(snapshot.habitsDone)/\(snapshot.habitsTotal) DONE",
                        color: snapshot.habitsDone == snapshot.habitsTotal ? Theme.lime : Theme.lime
                    )
                }
            }
            if let snapshot {
                if rows.isEmpty {
                    Text(snapshot.habitsTotal == 0 ? "Nothing scheduled today." : "Nothing left today.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                } else {
                    let live = rows.first { !$0.completed }?.id
                    ForEach(rows) { row in
                        QueueRow(row: row, live: row.id == live)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 4) {
                        Meter(ratio: snapshot.habitsTotal == 0 ? 0 : Double(snapshot.habitsDone) / Double(snapshot.habitsTotal))
                        Text("NEXT: \((rows.first { !$0.completed }?.title ?? "CLEAR").uppercased())")
                            .font(WidgetType.kicker)
                            .tracking(1.0)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                }
            } else {
                Text("Open Guardian")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text("No read yet")
                    .font(WidgetType.kicker)
                    .tracking(1.1)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct QueueRow: View {
    var row: WidgetScheduleRow
    var live: Bool

    var body: some View {
        HStack(spacing: 8) {
            QueueCheck(completed: row.completed, live: live)
            Text(row.title)
                .font(.system(size: live ? 14 : 12))
                .foregroundStyle(row.completed ? Theme.faint : Theme.text)
                .strikethrough(row.completed, color: Theme.faint)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(meta)
                .font(WidgetType.kicker)
                .tracking(0.4)
                .foregroundStyle(live ? Theme.lime : Theme.dim)
                .lineLimit(1)
        }
        .padding(.horizontal, live ? 8 : 0)
        .padding(.vertical, live ? 4 : 1)
        .background {
            if live {
                RoundedRectangle(cornerRadius: 6).fill(Theme.text.opacity(0.06))
            }
        }
        .opacity(row.completed ? 0.7 : 1)
    }

    private var meta: String {
        if row.status.contains("/") { return "\(row.time) · \(row.status.uppercased())" }
        if live { return "\(row.time) · PRIORITY ▲" }
        return "\(row.time) · \(row.status.uppercased())"
    }
}

private struct BudgetFace: View {
    var snapshot: WidgetSnapshot?

    private var lines: [WidgetBudgetLine] {
        snapshot?.budgets ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Spend // Budget Telemetry")
                    .font(WidgetType.kicker)
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let spend = snapshot?.spend, spend.hasCap {
                    StatusBadge(text: capBadge(spend), color: capColor(spend))
                }
            }
            if let spend = snapshot?.spend {
                HStack(alignment: .firstTextBaseline) {
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text(spend.spent)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("/ \(spend.limit)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.dim)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(spend.delta)
                        .font(WidgetType.kicker)
                        .tracking(0.6)
                        .foregroundStyle(spend.over ? Theme.coral : Theme.muted)
                        .lineLimit(1)
                }
                BudgetSpectrum(lines: lines.filter { $0.share > 0 })
                if lines.isEmpty {
                    Text(spend.hasCap ? "No category split yet." : "Set a cap to rank categories.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                } else {
                    ForEach(lines) { line in
                        HStack(spacing: 8) {
                            Text(line.name)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(amounts(line))
                                .font(WidgetType.kicker)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                            Text(mark(line))
                                .font(WidgetType.kicker)
                                .foregroundStyle(WidgetTone.color(line.tone))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                Text(spend.pace)
                    .font(WidgetType.kicker)
                    .tracking(1.0)
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            } else {
                Text("Open Guardian")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text("No read yet")
                    .font(WidgetType.kicker)
                    .tracking(1.1)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            }
        }
    }

    private func capBadge(_ spend: WidgetSpend) -> String {
        if spend.over { return "\(spend.percent)% ▲ OVER CAP" }
        if spend.watch { return "\(spend.percent)% ● WATCH" }
        return "\(spend.percent)% ● ON CAP"
    }

    private func capColor(_ spend: WidgetSpend) -> Color {
        if spend.over { return Theme.coral }
        if spend.watch { return Theme.amber }
        return Theme.lime
    }

    private func amounts(_ line: WidgetBudgetLine) -> String {
        line.limitLabel == "—" ? line.spentLabel : "\(line.spentLabel) / \(line.limitLabel)"
    }

    private func mark(_ line: WidgetBudgetLine) -> String {
        line.limitLabel == "—" ? line.mark : "\(line.percent)% \(line.mark)"
    }
}

private struct ReadyGauge: View {
    var snapshot: WidgetSnapshot?

    var body: some View {
        Gauge(value: Double(snapshot?.score ?? 0), in: 0 ... 100) {
            EmptyView()
        } currentValueLabel: {
            Text(snapshot?.score.map(String.init) ?? "—")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetLabel("Ready")
    }
}

private struct StreakGauge: View {
    var snapshot: WidgetSnapshot?

    var body: some View {
        let total = Double(max(snapshot?.cycleTotal ?? 7, 1))
        Gauge(value: Double(snapshot?.cycleDone ?? 0), in: 0 ... total) {
            EmptyView()
        } currentValueLabel: {
            Text(snapshot == nil ? "—" : "\(snapshot?.streak ?? 0)D")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetLabel("Streak")
    }
}

private struct LockTile: View {
    var snapshot: WidgetSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Circle()
                    .fill(.primary)
                    .frame(width: 6, height: 6)
                    .widgetAccentable()
                Spacer(minLength: 4)
                Text(snapshot?.stake?.amount ?? "—")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
            }
            Text((snapshot?.commitment?.title ?? snapshot?.stake?.title ?? "No lock").uppercased())
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .lineLimit(1)
            Text(detail)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .widgetAccentable()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detail: String {
        guard let commitment = snapshot?.commitment, commitment.total > 0 else {
            return snapshot?.stake?.locked == true ? "LOCK" : "OPEN"
        }
        let lock = snapshot?.stake?.locked == true ? "LOCK" : "OPEN"
        return "\(commitment.done)/\(commitment.total) · \(lock)"
    }
}

private struct KickerRow: View {
    var title: String
    var pip: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(WidgetType.kicker)
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            Spacer(minLength: 0)
            Circle()
                .fill(pip)
                .frame(width: 6, height: 6)
                .widgetAccentable()
        }
    }
}

private struct StatusBadge: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(WidgetType.kicker)
            .tracking(0.6)
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
    }
}

private struct SegmentBar: View {
    var filled: Int
    var total: Int = 10
    var color: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0 ..< total, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(index < filled ? color : Theme.text.opacity(0.08))
                    .widgetAccentable(index < filled)
            }
        }
        .frame(height: 8)
    }
}

private struct Meter: View {
    var ratio: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.08))
                Capsule()
                    .fill(Theme.lime)
                    .frame(width: geo.size.width * min(1, max(0, ratio)))
                    .widgetAccentable()
            }
        }
        .frame(height: 6)
    }
}

private struct BudgetSpectrum: View {
    var lines: [WidgetBudgetLine]

    var body: some View {
        GeometryReader { geo in
            let gap = CGFloat(max(lines.count - 1, 0)) * 2
            let usable = max(0, geo.size.width - gap)
            HStack(spacing: 2) {
                ForEach(lines) { line in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(WidgetTone.color(line.tone))
                        .frame(width: max(3, usable * line.share))
                        .widgetAccentable()
                }
            }
        }
        .frame(height: 8)
    }
}

private struct QueueCheck: View {
    var completed: Bool
    var live: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(completed || live ? Theme.lime : Theme.hairlineStrong, lineWidth: 1)
            if completed {
                RoundedRectangle(cornerRadius: 2).fill(Theme.lime)
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.bg)
            }
        }
        .frame(width: 14, height: 14)
        .widgetAccentable(completed || live)
    }
}

private enum WidgetType {
    static let kicker: Font = .system(size: 10, weight: .semibold, design: .monospaced)
}

private enum WidgetTone {
    static func color(_ name: String) -> Color {
        switch name {
        case "lime": Theme.lime
        case "amber": Theme.amber
        case "coral": Theme.coral
        case "quiet": Theme.quiet
        case "ice": Theme.ice
        case "muted": Theme.muted
        case "faint": Theme.faint
        case "dim": Theme.dim
        default: Theme.text
        }
    }
}

private extension WidgetSnapshot {
    var readinessTone: String {
        guard let score else { return "muted" }
        if score >= 70 { return "lime" }
        if score >= 50 { return "amber" }
        return "coral"
    }

    var readinessBadge: String {
        guard score != nil else { return "OPEN" }
        switch readinessTone {
        case "lime": return "● NOMINAL"
        case "amber": return "● WATCH"
        default: return "▲ ALERT"
        }
    }

    var readinessSegments: Int {
        guard let score else { return 0 }
        return min(10, max(0, Int((Double(score) / 10).rounded())))
    }

    var cycleDone: Int { weekDone ?? 0 }
    var cycleTotal: Int { max(weekTotal ?? 7, 1) }
}

private enum GuardianSample {
    static let snapshot = WidgetSnapshot(
        day: WidgetDay.key(),
        score: 74,
        archetype: "Steady",
        pillars: 4,
        habitsDone: 3,
        habitsTotal: 5,
        streak: 6,
        signals: [],
        rows: [
            WidgetScheduleRow(id: "1", time: "7:30 AM", title: "Morning Mobility & Hydration", status: "Health", completed: true, tone: "lime", startMinute: 7 * 60 + 30, endMinute: 8 * 60, durationMinutes: 30),
            WidgetScheduleRow(id: "2", time: "9:00 AM", title: "Deep Work / System Architecture", status: "Focus", completed: true, tone: "lime", startMinute: 9 * 60, endMinute: 10 * 60 + 30, durationMinutes: 90),
            WidgetScheduleRow(id: "3", time: "5:00 PM", title: "Ship iOS v1 Parity PR", status: "Priority", completed: false, tone: "lime", startMinute: 17 * 60, endMinute: 18 * 60, durationMinutes: 60),
            WidgetScheduleRow(id: "4", time: "7:00 PM", title: "Review Plaid Ledger Sync", status: "Finance", completed: false, tone: "faint", startMinute: 19 * 60, endMinute: 19 * 60 + 45, durationMinutes: 45),
            WidgetScheduleRow(id: "5", time: "9:30 PM", title: "Evening Protocol & Journal", status: "Routine", completed: false, tone: "faint", startMinute: 21 * 60 + 30, endMinute: 22 * 60, durationMinutes: 30),
        ],
        weekDone: 5,
        weekTotal: 7,
        stake: WidgetStake(amount: "$50.00", daysLeft: 3, locked: true, title: "Ship iOS v1 Parity"),
        spend: WidgetSpend(
            percent: 108,
            hasCap: true,
            over: true,
            watch: false,
            spent: "$2,160",
            limit: "$2,000",
            delta: "−$160 OVER",
            pace: "PACE: +$42/DAY VS TARGET"
        ),
        commitment: WidgetCommitment(
            title: "Ship iOS v1 Parity",
            done: 5,
            total: 7,
            target: "Target: Clean Water Fund",
            daysLeft: 3
        ),
        budgets: [
            WidgetBudgetLine(id: "food", name: "Dining & Coffee", spentLabel: "$680", limitLabel: "$500", percent: 136, tone: "coral", mark: "▲", share: 0.31),
            WidgetBudgetLine(id: "groceries", name: "Groceries", spentLabel: "$420", limitLabel: "$450", percent: 93, tone: "lime", mark: "●", share: 0.20),
            WidgetBudgetLine(id: "utilities", name: "Cloud & Infra", spentLabel: "$310", limitLabel: "$300", percent: 103, tone: "amber", mark: "▲", share: 0.15),
            WidgetBudgetLine(id: "transport", name: "Transit & Misc", spentLabel: "$750", limitLabel: "$750", percent: 100, tone: "muted", mark: "—", share: 0.34),
        ]
    )
}

private extension Array {
    func uniqued(by key: (Element) -> Int) -> [Element] {
        var seen = Set<Int>()
        return filter { seen.insert(key($0)).inserted }
    }
}
