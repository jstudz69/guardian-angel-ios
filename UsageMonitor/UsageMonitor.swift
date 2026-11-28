import DeviceActivity
import Foundation

final class UsageMonitor: DeviceActivityMonitor {
    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        let raw = activity.rawValue
        guard raw.hasPrefix("usage-") else { return }
        let habitId = String(raw.dropFirst("usage-".count))
        guard event.rawValue.hasPrefix("m-"), let minutes = Int(event.rawValue.dropFirst(2)) else { return }
        AppUsageLedger.record(habitId: habitId, minutes: minutes)
    }
}
