import SwiftUI

struct WatchFaceScreen: View {
    @Environment(WatchFaceStore.self) private var store

    private var board: WatchFaceBoard { store.face ?? .empty }
    private var live: Bool { store.face != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("INFOGRAPH")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FaceColor.tasks)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    slot("TL", TasksDial(done: board.tasksDone, total: board.tasksTotal, live: live))
                    slot("TR", SpendDial(percent: board.budgetPct, hasBudget: board.hasBudget, live: live))
                    slot("12", DueDial(time: board.nextTime, title: board.nextTitle, live: live))
                    slot("9", ProteinDial(grams: board.proteinG, goal: board.proteinGoalG, live: live))
                    slot("3", RecoveryDial(
                        strain: board.strainPct,
                        sleep: board.sleepPct,
                        recovery: board.recoveryPct,
                        strainTarget: board.strainTargetPct,
                        live: live
                    ))
                    slot("6", CaloriesDial(kcal: board.eatenKcal, goal: board.calorieGoal, live: live))
                }
                Text("Multicolor. Activity bottom left. Weather bottom right.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
    }

    private func slot<Content: View>(_ name: String, _ dial: Content) -> some View {
        VStack(spacing: 2) {
            dial.frame(width: 52, height: 52)
            Text(name)
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}
