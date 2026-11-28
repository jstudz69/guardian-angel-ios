import SwiftUI
import WatchConnectivity
import WidgetKit

/// Reads the phone's latest board inside the widget process, which is what the face actually draws.
final class FaceInbox: NSObject, WCSessionDelegate {
    static let shared = FaceInbox()
    private var started = false

    func pull() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.activationState == .activated {
            WidgetSnapshotStore.applyFaceContext(session.receivedApplicationContext)
            return
        }
        guard !started else { return }
        started = true
        session.delegate = self
        session.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        WidgetSnapshotStore.applyFaceContext(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        WidgetSnapshotStore.applyFaceContext(applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        WidgetSnapshotStore.applyFaceContext(userInfo)
    }
}

struct FaceEntry: TimelineEntry {
    var date: Date
    var board: WatchFaceBoard
    var live: Bool
}

struct FaceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry {
        FaceEntry(date: .now, board: .sample, live: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(entry(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        FaceInbox.shared.pull()
        let current = entry(preview: false)
        let refresh = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [current], policy: .after(refresh)))
    }

    private func entry(preview: Bool) -> FaceEntry {
        if let board = WidgetSnapshotStore.loadFace() {
            return FaceEntry(date: .now, board: board, live: true)
        }
        if preview {
            return FaceEntry(date: .now, board: .sample, live: true)
        }
        return FaceEntry(date: .now, board: .empty, live: false)
    }
}

@main
struct GuardianFaceBundle: WidgetBundle {
    var body: some Widget {
        TasksDialWidget()
        SpendDialWidget()
        DueDialWidget()
        ProteinDialWidget()
        RecoveryDialWidget()
        CaloriesDialWidget()
    }
}

struct TasksDialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TasksDial", provider: FaceProvider()) { entry in
            TasksFace(entry: entry)
                .facePlate()
        }
        .configurationDisplayName("Tasks")
        .description("Top left of Infograph. Tasks done over today’s list.")
        .supportedFamilies([.accessoryCorner, .accessoryCircular])
    }
}

struct SpendDialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SpendDial", provider: FaceProvider()) { entry in
            SpendFace(entry: entry)
                .facePlate()
        }
        .configurationDisplayName("Spend")
        .description("Top right of Infograph. Percent of the monthly budget.")
        .supportedFamilies([.accessoryCorner, .accessoryCircular])
    }
}

struct DueDialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DueDial", provider: FaceProvider()) { entry in
            DueDial(time: entry.board.nextTime, title: entry.board.nextTitle, live: entry.live)
                .facePlate()
        }
        .configurationDisplayName("Due")
        .description("12 o’clock subdial. Next open task and its time.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct ProteinDialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ProteinDial", provider: FaceProvider()) { entry in
            ProteinDial(grams: entry.board.proteinG, goal: entry.board.proteinGoalG, live: entry.live)
                .facePlate()
        }
        .configurationDisplayName("Protein")
        .description("9 o’clock subdial. Protein logged against today’s goal.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct RecoveryDialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecoveryDial", provider: FaceProvider()) { entry in
            RecoveryDial(
                strain: entry.board.strainPct,
                sleep: entry.board.sleepPct,
                recovery: entry.board.recoveryPct,
                strainTarget: entry.board.strainTargetPct,
                live: entry.live
            )
                .facePlate()
        }
        .configurationDisplayName("Readiness")
        .description("3 o’clock subdial. Strain, sleep, and recovery. Green is in range, red is off.")
        .supportedFamilies([.accessoryCircular])
    }
}

private struct TasksFace: View {
    var entry: FaceEntry

    var body: some View {
        TasksDial(
            done: entry.board.tasksDone,
            total: entry.board.tasksTotal,
            live: entry.live
        )
    }
}

private struct SpendFace: View {
    var entry: FaceEntry

    var body: some View {
        SpendDial(
            percent: entry.board.budgetPct,
            hasBudget: entry.board.hasBudget,
            live: entry.live
        )
    }
}

struct CaloriesDialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CaloriesDial", provider: FaceProvider()) { entry in
            CaloriesDial(kcal: entry.board.eatenKcal, goal: entry.board.calorieGoal, live: entry.live)
                .facePlate()
        }
        .configurationDisplayName("Calories")
        .description("6 o’clock subdial. Calories logged today against the daily target.")
        .supportedFamilies([.accessoryCircular])
    }
}
