import SwiftUI

struct FoodView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(SessionStore.self) private var session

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
    @State private var quantity = 1.0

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
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .bottom, spacing: 16) {
                            Text("\(Int(totals.calories))")
                                .font(.system(size: 72, weight: .medium))
                                .tracking(-2)
                                .foregroundStyle(totals.calories == 0 ? Theme.amber : Theme.text)
                            VStack(alignment: .leading, spacing: 4) {
                                NightKicker(text: "kcal of \(Int(MacroGoals.calories).formatted())")
                                Text(totals.count == 0 ? "Nothing logged yet" : "\(totals.count) item\(totals.count == 1 ? "" : "s") today")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(.bottom, 8)
                        }
                        NightSegments(filled: Int(min(10, (pct / 10).rounded(.down))))
                        HStack(alignment: .top, spacing: 14) {
                            macroColumn("Protein", value: totals.proteinG, goal: MacroGoals.proteinG, color: Theme.lime)
                            macroColumn("Carbs", value: totals.carbsG, goal: MacroGoals.carbsG, color: Theme.amber)
                            macroColumn("Fat", value: totals.fatG, goal: MacroGoals.fatG, color: Theme.ice)
                        }
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    VStack(alignment: .leading, spacing: 10) {
                        NightKicker(text: "Log fast")
                        HStack(spacing: 8) {
                            NightAction(label: "Describe") { showDescribe = true }
                            NightAction(label: "Search", solid: false) { showDescribe = true }
                        }
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    HStack {
                        NightKicker(text: "Today")
                        Spacer()
                        NightKicker(text: "kcal")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                    ForEach(MealType.allCases) { item in
                        let mealLogs = logs.filter { $0.meal == item }
                        let kcal = mealLogs.reduce(0) { $0 + $1.calories * ($1.quantity == 0 ? 1 : $1.quantity) }
                        Button {
                            meal = item
                            showDescribe = true
                        } label: {
                            HStack(spacing: 14) {
                                Text(item.label)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .tracking(0.8)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Theme.faint)
                                    .frame(width: 74, alignment: .leading)
                                Text(mealLogs.isEmpty ? "Not logged" : mealLogs.map(\.name).joined(separator: ", "))
                                    .font(.system(size: 16))
                                    .foregroundStyle(mealLogs.isEmpty ? Theme.faint : Theme.text)
                                    .lineLimit(1)
                                Spacer()
                                if mealLogs.isEmpty {
                                    Text("+ Add")
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.lime)
                                } else {
                                    Text("\(Int(kcal))")
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 22)
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 14) {
                        Text("Yesterday")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.faint)
                            .frame(width: 74, alignment: .leading)
                        Text(yLogs.isEmpty ? "Not logged" : "\(yLogs.count) meals")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        if !yLogs.isEmpty {
                            Text("\(Int(yTotals.calories))")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Theme.text)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 22)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    Text("Nutrition data via FatSecret")
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)

                    if !logs.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            NightKicker(text: "Logged")
                                .padding(.bottom, 8)
                            ForEach(logs) { log in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(log.name).foregroundStyle(Theme.text)
                                        Text(log.meal.label).font(.system(size: 12)).foregroundStyle(Theme.faint)
                                    }
                                    Spacer()
                                    Text("\(Int(log.calories * (log.quantity == 0 ? 1 : log.quantity)))")
                                    Button {
                                        Task { await store.removeFood(id: log.id) }
                                    } label: {
                                        Image(systemName: "xmark").foregroundStyle(Theme.quiet)
                                    }
                                }
                                .padding(.vertical, 10)
                                .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                            }
                        }
                        .padding(20)
                    }
                }
                .padding(.bottom, 88)
            }
        }
        .background(Theme.bg)
        .sheet(isPresented: $showDescribe) {
            describeSheet
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
    }

    private func macroColumn(_ title: String, value: Double, goal: Double, color: Color) -> some View {
        let pct = goal > 0 ? value / goal * 100 : 0
        let left = goal - value
        let meter = pct > 100 ? Theme.coral : color
        return VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.dim)
            Text("\(Int(value.rounded()))")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(pct > 100 ? Theme.coral : Theme.text)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(left >= 0 ? "\(Int(left.rounded()))g left" : "\(Int((-left).rounded()))g over")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            NightMeter(pct: pct, color: meter)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hit.displayName).foregroundStyle(Theme.text)
                                Text(hit.calories.map { "\(Int($0)) cal" } ?? "Tap to choose serving")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.faint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let pendingHit {
                VStack(alignment: .leading, spacing: 10) {
                    NightKicker(text: pendingHit.displayName, color: Theme.lime)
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
                        NightKicker(text: "Quantity")
                        Spacer()
                        Button("–") { quantity = max(0.5, quantity - 0.5) }
                            .foregroundStyle(Theme.lime)
                        Text(quantity.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(quantity))" : String(format: "%.1f", quantity))
                            .foregroundStyle(Theme.text)
                            .frame(width: 36)
                        Button("+") { quantity += 0.5 }
                            .foregroundStyle(Theme.lime)
                    }
                    NightAction(label: "Log \(Int((selectedServing?.calories ?? pendingHit.calories ?? 0) * quantity)) kcal") {
                        Task {
                            await logPending()
                            showDescribe = false
                        }
                    }
                }
            }

            NightField(title: "Or name it yourself", text: $customName)
            NightField(title: "Calories", text: $customKcal, keyboard: .decimalPad)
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

    private func pick(hit: FoodSearchHit) async {
        pendingHit = hit
        quantity = 1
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
        guard let hit = pendingHit else { return }
        let serving = selectedServing
        await store.addFood(
            FoodLog(
                id: newId(),
                date: today,
                meal: meal,
                foodId: hit.foodId,
                servingId: serving?.servingId ?? hit.servingId ?? "default",
                name: hit.name,
                brand: hit.brand,
                servingDescription: serving?.description ?? hit.servingDescription ?? "1 serving",
                quantity: quantity,
                calories: serving?.calories ?? hit.calories ?? 0,
                proteinG: serving?.proteinG ?? hit.proteinG ?? 0,
                carbsG: serving?.carbsG ?? hit.carbsG ?? 0,
                fatG: serving?.fatG ?? hit.fatG ?? 0,
                loggedAt: ISO8601DateFormatter().string(from: Date())
            )
        )
        query = ""
        hits = []
        pendingHit = nil
        servings = []
        quantity = 1
    }

    private func logCustom() async {
        guard let kcal = Double(customKcal) else { return }
        await store.addFood(
            FoodLog(
                id: newId(),
                date: today,
                meal: meal,
                foodId: "custom:\(newId())",
                servingId: "default",
                name: customName,
                brand: nil,
                servingDescription: "1 serving",
                quantity: 1,
                calories: kcal,
                proteinG: 0,
                carbsG: 0,
                fatG: 0,
                loggedAt: ISO8601DateFormatter().string(from: Date())
            )
        )
        customName = ""
        customKcal = ""
    }
}
