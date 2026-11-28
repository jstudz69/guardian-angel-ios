import FamilyControls
import SwiftUI

struct ForegroundUsageSection: View {
    @Binding var draft: ForegroundUsageDraft
    var itemId: String?

    @Environment(AppUsageStore.self) private var usage
    @State private var showPicker = false

    private var minuteChoices: [Int] {
        let presets = [15, 20, 30, 45, 60]
        guard presets.contains(draft.minutes) else { return (presets + [draft.minutes]).sorted() }
        return presets
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            InstrumentToggle(
                title: "Count foreground time",
                detail: "Uses Screen Time. The count is how long the picked app is open on screen, including menus.",
                systemImage: "iphone",
                isOn: $draft.enabled
            )
            if draft.enabled {
                if let itemId, usage.isTracking(itemId) {
                    Text("Today · \(usage.statusLabel(for: itemId))")
                        .font(TypeScale.kicker)
                        .tracking(1.0)
                        .textCase(.uppercase)
                        .foregroundStyle(usage.metTarget(itemId) ? Theme.lime : Theme.amber)
                }
                Button(action: pickApp) {
                    Text(StoredUsage.hasSelection(draft.selection) ? "Change app" : "Choose app")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.bg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Theme.lime)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                selectedApps
                Text("Minutes")
                    .font(TypeScale.labelMd)
                    .tracking(1.3)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
                NightChipRow(items: minuteChoices.map { ($0, "\($0)") }, selected: draft.minutes) { draft.minutes = $0 }
                if let lastError = usage.lastError, !lastError.isEmpty {
                    Text(lastError)
                        .font(TypeScale.bodySm)
                        .foregroundStyle(Theme.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if usage.authorizationStatus == .denied {
                    Text("Screen Time access is off. Turn Trellis on under Settings → Screen Time → Apps With Screen Time Access.")
                        .font(TypeScale.bodySm)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .familyActivityPicker(
            headerText: "Pick the app to count",
            footerText: "Minutes are time this app is open on screen.",
            isPresented: $showPicker,
            selection: $draft.selection
        )
        .onChange(of: draft.enabled) { _, on in
            guard on else { return }
            Task { _ = await usage.authorize() }
        }
    }

    @ViewBuilder
    private var selectedApps: some View {
        let apps = Array(draft.selection.applicationTokens)
        let categories = Array(draft.selection.categoryTokens)
        let sites = Array(draft.selection.webDomainTokens)
        if apps.isEmpty && categories.isEmpty && sites.isEmpty {
            Text("No app picked yet. The habit starts counting after you choose one and save.")
                .font(TypeScale.bodySm)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(apps, id: \.self) { token in
                    Label(token)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.text)
                }
                ForEach(categories, id: \.self) { token in
                    Label(token)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.text)
                }
                ForEach(sites, id: \.self) { token in
                    Label(token)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.text)
                }
            }
        }
    }

    private func pickApp() {
        Task {
            guard await usage.authorize() else { return }
            showPicker = true
        }
    }
}
