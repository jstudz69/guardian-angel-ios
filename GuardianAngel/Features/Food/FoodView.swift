import SwiftUI

struct FoodView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(SessionStore.self) private var session
    @Environment(HealthMetricsStore.self) private var health

    @State private var pane: FoodPane = .nutrition
    @State private var query = ""
    @State private var hits: [FoodSearchHit] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var meal: MealType = .forHour()
    @State private var customName = ""
    @State private var customKcal = ""
    @State private var showDescribe = false
    @State private var pendingHit: FoodSearchHit?
    @State private var servings: [FoodServingOption] = []
    @State private var selectedServingId: String?
    @State private var amountText = "1"
    @State private var measure: FoodUnit = .serving
    @State private var customAmount = "100"
    @State private var customUnit: FoodUnit = .gram

    private var today: String { dateKey() }

    var body: some View {
        let logs = store.data.foodLogs.filter { $0.date == today }.sorted { $0.loggedAt > $1.loggedAt }
        let totals = dailyFoodTotals(store.data.foodLogs, date: today)
        let pct = MacroGoals.calories > 0 ? totals.calories / MacroGoals.calories * 100 : 0
        let gaps = blankFoodDaysThisMonth(store.data.foodLogs.map(\.date), today: today)
        let yesterday = addDays(today, -1)
        let yLogs = store.data.foodLogs.filter { $0.date == yesterday }
        let yTotals = dailyFoodTotals(store.data.foodLogs, date: yesterday)

        VStack(spacing: 0) {
            NightHeader(
                tab: .food,
                eyebrow: "Food · \(Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))",
                status: gaps > 0 ? "● \(gaps) gaps" : "on track",
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        NightChip(label: "Nutrition", on: pane == .nutrition) { pane = .nutrition }
                        NightChip(label: "Biometrics", on: pane == .biometrics) { pane = .biometrics }
                        Spacer()
                    }
                    if pane == .nutrition {
                        nutritionBay(totals: totals, pct: pct)
                        logBay
                        feedBay(logs: logs)
                        if !yLogs.isEmpty {
                            Text("Yesterday \(Int(yTotals.calories)) kcal · \(yLogs.count) meals")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.muted)
                                .padding(.horizontal, 4)
                        }
                        Text(gaps > 0 ? "\(gaps) blank days this month · FatSecret" : "Nutrition data via FatSecret")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.dim)
                    } else {
                        foodBiometrics
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 108)
            }
        }
        .background(Theme.bg)
        .sheet(isPresented: $showDescribe) {
            describeSheet
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
    }

    private func nutritionBay(totals: FoodTotals, pct: Double) -> some View {
        let remaining = max(0, MacroGoals.calories - totals.calories)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                NightKicker(text: "Daily nutrition · target \(Int(MacroGoals.calories).formatted())", color: Theme.lime)
                Spacer()
                Text("Remaining \(Int(remaining))")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.muted)
            }
            HStack(alignment: .lastTextBaseline) {
                Text("\(Int(totals.calories))")
                    .font(.system(size: 56, weight: .medium))
                    .tracking(-1.5)
                    .foregroundStyle(totals.calories == 0 ? Theme.amber : Theme.text)
                Text("kcal")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                Spacer()
                Text(String(format: "%.1f%%", min(pct, 999)))
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(pct > 100 ? Theme.coral : Theme.lime)
            }
            NightSegments(filled: Int(min(10, (pct / 10).rounded(.down))))
            HStack(spacing: 8) {
                macroPill("Pro", value: totals.proteinG, goal: MacroGoals.proteinG)
                macroPill("Cho", value: totals.carbsG, goal: MacroGoals.carbsG)
                macroPill("Fat", value: totals.fatG, goal: MacroGoals.fatG)
            }
        }
        .padding(16)
        .instrumentCard()
    }

    private func macroPill(_ title: String, value: Double, goal: Double) -> some View {
        let pct = goal > 0 ? Int((value / goal * 100).rounded()) : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title.uppercased())
                Spacer()
                Text("\(pct)%")
                    .foregroundStyle(pct > 100 ? Theme.coral : Theme.lime)
            }
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.muted)
            Text("\(Int(value.rounded()))/\(Int(goal.rounded()))g")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            NightMeter(pct: Double(pct), color: pct > 100 ? Theme.coral : Theme.lime)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var logBay: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.muted)
                TextField("Quick log food or scan…", text: $query)
                    .foregroundStyle(Theme.text)
                    .tint(Theme.lime)
                    .onChange(of: query) { _, value in
                        Task { await search(value) }
                    }
                Button {
                    showDescribe = true
                } label: {
                    Text("+ Log")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.lime)
                }
                .buttonStyle(.plain)
            }
            if searching { ProgressView().tint(Theme.lime) }
            if let searchError {
                Text(searchError).font(.system(size: 12)).foregroundStyle(Theme.coral)
            }
            ForEach(hits.prefix(6)) { hit in
                Button {
                    Task { await pick(hit: hit); showDescribe = true }
                } label: {
                HStack(spacing: 10) {
                    FoodTileView(name: hit.name, brand: hit.brand, size: 36)
                    Text(hit.displayName)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer()
                        Text(hit.calories.map { "\(Int($0))" } ?? "—")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.lime)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .instrumentCard()
    }

    private func feedBay(logs: [FoodLog]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NightKicker(text: "Chronological feed")
                Text("\(logs.count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.bg)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.lime))
                Spacer()
                NightKicker(text: "Filter: today")
            }
            if logs.isEmpty {
                Text("Nothing logged today. Search above or use + Log.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
            ForEach(logs) { log in
                let qty = log.quantity == 0 ? 1 : log.quantity
                HStack(alignment: .top, spacing: 10) {
                    FoodTileView(name: log.name, brand: log.brand, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(log.name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                        Text("\(log.meal.label) · \(log.portionLabel) · \(Int(log.proteinG * qty))p \(Int(log.carbsG * qty))c \(Int(log.fatG * qty))f")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(Int(log.calories * qty))")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text("kcal")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.dim)
                        Button {
                            Task { await store.removeFood(id: log.id) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.quiet)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .instrumentCard()
    }

    private var foodBiometrics: some View {
        let today = health.days.first { $0.date == dateKey() } ?? health.days.first
        let sleep = today?.sleepAsleepMinutes.map { $0 / 60 }
        return VStack(alignment: .leading, spacing: 12) {
            metricLine("Sleep", value: sleep.map { String(format: "%.1f hrs", $0) } ?? "—", detail: "Last night")
            metricLine("Steps", value: today?.steps.map { "\(Int($0))" } ?? "—", detail: "Today")
            metricLine("Resting HR", value: today?.restingHeartRate.map { "\(Int($0)) bpm" } ?? "—", detail: "Today")
            metricLine("HRV", value: today?.hrvSdnnMs.map { "\(Int($0)) ms" } ?? "—", detail: "SDNN")
            if health.summary?.connected != true {
                Text("Connect Apple Health in Profile to fill these readings. The Health tab has the full telemetry deck.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func metricLine(_ title: String, value: String, detail: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                NightKicker(text: title)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text(value)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Theme.text)
        }
        .padding(14)
        .instrumentCard()
    }

    private var describeSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            NightKicker(text: "Log \(meal.label)")
            HStack(spacing: 8) {
                ForEach(MealType.allCases) { item in
                    NightChip(label: item.label, on: meal == item) { meal = item }
                }
            }
            NightField(title: "Search a food, brand or barcode…", text: $query)
                .onChange(of: query) { _, value in
                    Task { await search(value) }
                }
            if searching { ProgressView().tint(Theme.lime) }
            if let searchError {
                Text(searchError).font(.system(size: 13)).foregroundStyle(Theme.coral)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(hits.prefix(12)) { hit in
                        Button {
                            Task { await pick(hit: hit) }
                        } label: {
                            HStack(spacing: 10) {
                                FoodTileView(name: hit.name, brand: hit.brand, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.displayName).foregroundStyle(Theme.text)
                                    Text(hit.calories.map { "\(Int($0)) cal" } ?? "Tap to choose serving")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.faint)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 10)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let pendingHit {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        FoodTileView(name: pendingHit.name, brand: pendingHit.brand, size: 56)
                        NightKicker(text: pendingHit.displayName, color: Theme.lime)
                    }
                    if servings.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(servings) { serving in
                                    NightChip(label: serving.description, on: selectedServingId == serving.servingId) {
                                        selectedServingId = serving.servingId
                                    }
                                }
                            }
                        }
                    } else if let serving = servings.first {
                        Text(serving.description)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                    HStack {
                        NightKicker(text: "Amount")
                        Spacer()
                        Button("–") { nudgeAmount(-1) }
                            .foregroundStyle(Theme.lime)
                        TextField("1", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 16, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .frame(width: 72)
                        Button("+") { nudgeAmount(1) }
                            .foregroundStyle(Theme.lime)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(portionUnits) { unit in
                                NightChip(label: unit.label, on: measure == unit) {
                                    selectMeasure(unit)
                                }
                            }
                        }
                    }
                    if portionUnits.count == 1 {
                        Text("No gram weight on this food, so the amount stays in servings.")
                            .font(TypeScale.bodySm)
                            .foregroundStyle(Theme.muted)
                    }
                    NightAction(label: "Log \(Int(pendingResolved?.totalCalories ?? 0)) kcal", enabled: pendingResolved != nil) {
                        Task {
                            await logPending()
                            showDescribe = false
                        }
                    }
                }
            }

            NightField(title: "Or name it yourself", text: $customName)
            HStack {
                NightKicker(text: "Amount")
                Spacer()
                TextField("100", text: $customAmount)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .frame(width: 80)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FoodUnit.customChoices) { unit in
                        NightChip(label: unit.label, on: customUnit == unit) { customUnit = unit }
                    }
                }
            }
            NightField(title: "Calories for this amount", text: $customKcal, keyboard: .decimalPad)
            NightAction(label: "Log custom", enabled: !customName.isEmpty && Double(customKcal) != nil) {
                Task {
                    await logCustom()
                    showDescribe = false
                }
            }
        }
        .padding(24)
        .background(Theme.bg)
    }

    private func search(_ value: String) async {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            hits = []
            searchError = nil
            searching = false
            return
        }
        searching = true
        searchError = nil
        do {
            try await Task.sleep(for: .milliseconds(280))
            guard query.trimmingCharacters(in: .whitespaces) == trimmed else { return }
            let response = try await session.api.searchFoods(trimmed)
            guard query.trimmingCharacters(in: .whitespaces) == trimmed else { return }
            hits = response.results
            if hits.isEmpty {
                searchError = trimmed.allSatisfy(\.isNumber)
                    ? "No FatSecret match for that barcode."
                    : "No FatSecret matches. Try a brand name or log it yourself below."
            }
            searching = false
        } catch is CancellationError {
            if query.trimmingCharacters(in: .whitespaces) == trimmed {
                searching = false
            }
        } catch {
            guard query.trimmingCharacters(in: .whitespaces) == trimmed else { return }
            searchError = await friendlyFoodError(error)
            hits = []
            searching = false
        }
    }

    private var selectedServing: FoodServingOption? {
        servings.first { $0.servingId == selectedServingId } ?? servings.first
    }

    private var portionUnits: [FoodUnit] {
        FoodPortion.units(in: servings)
    }

    private var amountValue: Double {
        Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var pendingResolved: FoodPortion.Resolved? {
        FoodPortion.resolve(servings: servings, servingId: selectedServingId, unit: measure, amount: amountValue)
    }

    private func setAmount(_ value: Double) {
        let clamped = max(measure.minimum, value)
        if abs(clamped.rounded() - clamped) < 0.05 {
            amountText = String(Int(clamped.rounded()))
        } else {
            amountText = String(format: "%.1f", clamped)
        }
    }

    private func nudgeAmount(_ direction: Double) {
        setAmount(amountValue + direction * measure.step)
    }

    private func selectMeasure(_ next: FoodUnit) {
        guard next != measure else { return }
        if let converted = FoodPortion.convert(amount: amountValue, from: measure, to: next, servings: servings, servingId: selectedServingId) {
            measure = next
            setAmount(converted)
        } else {
            measure = next
            switch next {
            case .gram, .milliliter: setAmount(100)
            case .ounce, .fluidOunce, .serving: setAmount(1)
            default: setAmount(1)
            }
        }
    }

    private func pick(hit: FoodSearchHit) async {
        pendingHit = hit
        amountText = "1"
        measure = .serving
        searchError = nil
        do {
            let detail = try await session.api.foodDetail(hit.foodId)
            if detail.servings.isEmpty { throw APIClientError.badStatus(404, "FatSecret returned no servings.") }
            servings = detail.servings
            selectedServingId = (detail.servings.first(where: { $0.isDefault == true }) ?? detail.servings.first)?.servingId
        } catch {
            searchError = await friendlyFoodError(error)
            servings = [
                FoodServingOption(
                    servingId: hit.servingId ?? "default",
                    description: hit.servingDescription ?? "1 serving",
                    calories: hit.calories ?? 0,
                    proteinG: hit.proteinG ?? 0,
                    carbsG: hit.carbsG ?? 0,
                    fatG: hit.fatG ?? 0,
                    isDefault: true
                )
            ]
            selectedServingId = servings.first?.servingId
        }
    }

    private func friendlyFoodError(_ error: Error) async -> String {
        if case .rateLimited(let message, _) = error as? APIClientError {
            return message
        }
        let message = error.localizedDescription
        let shouldProbe =
            message.localizedCaseInsensitiveContains("invalid ip")
            || message.localizedCaseInsensitiveContains("fatsecret")
            || message.localizedCaseInsensitiveContains("HTTP 500")
            || message.localizedCaseInsensitiveContains("food search")
        if shouldProbe, let status = try? await session.api.foodStatus(), status.tokenOk != true {
            if let guidance = status.guidance, !guidance.isEmpty {
                if let ip = status.outboundIp, !ip.isEmpty {
                    return "FatSecret blocked outbound IP \(ip). \(guidance)"
                }
                return guidance
            }
        }
        if message.localizedCaseInsensitiveContains("invalid ip") {
            return "FatSecret blocked this Railway outbound IP. Add the static outbound IPs from Railway Settings → Networking, not the public *.up.railway.app address. No iOS rebuild is needed for the allowlist."
        }
        if message.localizedCaseInsensitiveContains("sign in") {
            return "Sign in to search FatSecret."
        }
        if message.localizedCaseInsensitiveContains("html") {
            return "FatSecret search is not responding. Try again in a moment."
        }
        if message.localizedCaseInsensitiveContains("timed out") || message.localizedCaseInsensitiveContains("timeout") {
            return "FatSecret timed out. Try a shorter search."
        }
        return message
    }

    private func logPending() async {
        guard let hit = pendingHit, let portion = pendingResolved else { return }
        await store.addFood(
            FoodLog(
                id: newId(),
                date: today,
                meal: meal,
                foodId: hit.foodId,
                servingId: portion.servingId,
                name: hit.name,
                brand: hit.brand,
                servingDescription: portion.servingDescription,
                quantity: portion.quantity,
                calories: portion.calories,
                proteinG: portion.proteinG,
                carbsG: portion.carbsG,
                fatG: portion.fatG,
                loggedAt: ISO8601DateFormatter().string(from: Date())
            )
        )
        query = ""
        hits = []
        pendingHit = nil
        servings = []
        amountText = "1"
        measure = .serving
    }

    private func logCustom() async {
        guard let kcal = Double(customKcal.replacingOccurrences(of: ",", with: ".")) else { return }
        let amount = max(Double(customAmount.replacingOccurrences(of: ",", with: ".")) ?? 1, customUnit.minimum)
        await store.addFood(
            FoodLog(
                id: newId(),
                date: today,
                meal: meal,
                foodId: "custom:\(newId())",
                servingId: "default",
                name: customName,
                brand: nil,
                servingDescription: customUnit.label,
                quantity: amount,
                calories: kcal / amount,
                proteinG: 0,
                carbsG: 0,
                fatG: 0,
                loggedAt: ISO8601DateFormatter().string(from: Date())
            )
        )
        customName = ""
        customKcal = ""
        customAmount = "100"
        customUnit = .gram
    }
}

private enum FoodPane { case nutrition, biometrics }
