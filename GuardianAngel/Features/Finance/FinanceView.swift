import SwiftUI

struct FinanceView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(SessionStore.self) private var session
    @Environment(PlaidStore.self) private var plaid
    @State private var presenter = AuthPresenter()
    @State private var showAdd = false
    @State private var amount = ""
    @State private var description = ""
    @State private var category: SpendCategory = .other
    @State private var isIncome = false
    @State private var budgetCategory: SpendCategory = .food
    @State private var budgetLimit = ""

    private var range: (start: String, end: String) { lastNDaysRange(30) }

    var body: some View {
        let data = store.data
        let period = ledger(data: data)
        let spent = period.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let income = period.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        let budgetTotal = data.budgets.reduce(0) { $0 + $1.monthlyLimit }
        let pct = budgetTotal > 0 ? (spent / budgetTotal) * 100 : 0
        let filled = budgetTotal > 0 ? min(10, Int((pct / 10).rounded(.down))) : 0
        let over = budgetTotal > 0 && spent > budgetTotal

        VStack(spacing: 0) {
            NightHeader(
                tab: .finance,
                eyebrow: "Finance · \(monthLabel())",
                status: plaid.statusLabel,
                actionLabel: "Add",
                onAction: { showAdd = true },
                onOpenProfile: onOpenProfile
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        NightKicker(text: "Spent · last 30 days")
                        HStack(alignment: .bottom, spacing: 14) {
                            Text(spent > 0 ? formatDollars(spent) : "—")
                                .font(.system(size: 56, weight: .medium))
                                .tracking(-1.5)
                                .foregroundStyle(Theme.text)
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                            VStack(alignment: .leading, spacing: 4) {
                                if budgetTotal > 0 {
                                    NightKicker(text: "\(Int(pct))% of \(formatDollars(budgetTotal))", color: over ? Theme.coral : Theme.lime)
                                }
                                Text("\(daysLeftInMonth()) days left")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(.bottom, 6)
                        }
                        NightSegments(filled: filled, overflow: over)
                        HStack {
                            Text("\(formatDollars(income)) earned · net \(formatDollars(income - spent))")
                            Spacer()
                            if over {
                                Text("\(formatDollars(spent - budgetTotal)) over")
                                    .foregroundStyle(Theme.coral)
                            }
                        }
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.dim)
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    balances

                    VStack(alignment: .leading, spacing: 7) {
                        NightKicker(text: "Guardian read", color: Theme.lime)
                        Text(financeRead(spent: spent, income: income, over: over, data: data, period: period))
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.text.opacity(0.82))
                    }
                    .padding(20)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

                    HStack {
                        NightKicker(text: "Categories")
                        Spacer()
                        NightKicker(text: "Spent / limit")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                    let rows = SpendCategory.allCases
                        .filter { $0 != .income }
                        .map { cat -> (SpendCategory, Double, Double) in
                            let spend = period.filter { !$0.isIncome && $0.category == cat.rawValue }.reduce(0) { $0 + $1.amount }
                            let limit = data.budgets.first { $0.category == cat.rawValue }?.monthlyLimit ?? 0
                            return (cat, spend, limit)
                        }
                        .filter { $0.1 > 0 || $0.2 > 0 }
                        .sorted { $0.1 > $1.1 }

                    if rows.isEmpty {
                        Text("No categories yet this month")
                            .font(TypeScale.body)
                            .foregroundStyle(Theme.muted)
                            .padding(20)
                    } else {
                        ForEach(rows, id: \.0) { cat, spend, limit in
                            let ratio = limit > 0 ? spend / limit : 0
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(cat.label)
                                        .font(.system(size: 17, weight: ratio >= 1 ? .medium : .regular))
                                        .foregroundStyle(Theme.text)
                                    Spacer()
                                    if limit > 0 {
                                        Text("\(formatDollars(spend)) ")
                                            .foregroundStyle(Theme.text)
                                        + Text("/ \(formatDollars(limit)) ")
                                            .foregroundStyle(Theme.dim)
                                        + Text("\(Int(ratio * 100))%")
                                            .foregroundStyle(ratio >= 1 ? Theme.lime : ratio >= 0.85 ? Theme.amber : Theme.dim)
                                    } else {
                                        Text(formatDollars(spend)).foregroundStyle(Theme.text)
                                    }
                                }
                                .font(.system(size: 15))
                                if limit > 0 {
                                    NightMeter(pct: ratio * 100, color: ratio >= 1 ? Theme.lime : ratio >= 0.85 ? Theme.amber : Theme.text.opacity(0.35))
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 11)
                            .background(ratio >= 1 ? Theme.urgentFill : Color.clear)
                            .overlay(alignment: .leading) {
                                if ratio >= 1 { Rectangle().fill(Theme.lime).frame(width: 3) }
                            }
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        NightKicker(text: "Set a limit")
                        HStack {
                            Picker("Category", selection: $budgetCategory) {
                                ForEach(SpendCategory.allCases.filter { $0 != .income }) { cat in
                                    Text(cat.label).tag(cat)
                                }
                            }
                            .tint(Theme.lime)
                            TextField("Limit", text: $budgetLimit)
                                .keyboardType(.decimalPad)
                                .padding(10)
                                .background(Theme.fill)
                                .foregroundStyle(Theme.text)
                            Button("Save") {
                                guard let value = Double(budgetLimit), value > 0 else { return }
                                Task { await store.addBudget(category: budgetCategory.rawValue, monthlyLimit: value) }
                                budgetLimit = ""
                            }
                            .foregroundStyle(Theme.lime)
                        }
                    }
                    .padding(20)

                    VStack(alignment: .leading, spacing: 0) {
                        NightKicker(text: "Recent")
                            .padding(.bottom, 8)
                        ForEach(period.sorted { $0.date > $1.date }.prefix(8)) { tx in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tx.name.isEmpty ? categoryLabel(tx.category, custom: data.customCategories) : tx.name)
                                        .foregroundStyle(Theme.text)
                                    Text("\(tx.date) · \(categoryLabel(tx.category, custom: data.customCategories))")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.faint)
                                }
                                Spacer()
                                Text((tx.isIncome ? "+" : "−") + formatDollars(tx.amount))
                                    .foregroundStyle(tx.isIncome ? Theme.lime : Theme.text)
                            }
                            .font(.system(size: 15))
                            .padding(.vertical, 12)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        if period.isEmpty {
                            Text(plaid.isConnected
                                 ? "Bank is linked. Transactions will show once Plaid syncs."
                                 : "Connect a bank or log a purchase to start the ledger.")
                                .font(TypeScale.body)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(20)

                    bankActions
                }
                .padding(.bottom, 88)
            }
            .refreshable {
                await store.refresh()
                await plaid.refresh(api: session.api)
            }
        }
        .background(Theme.bg)
        .sheet(isPresented: $showAdd) {
            addSheet
                .presentationDetents([.medium])
                .preferredColorScheme(.dark)
        }
    }

    private struct LedgerRow: Identifiable {
        var id: String
        var date: String
        var name: String
        var amount: Double
        var category: String
        var isIncome: Bool
    }

    private func ledger(data: AppData) -> [LedgerRow] {
        if plaid.isConnected {
            return plaid.posted(in: range).map {
                LedgerRow(
                    id: $0.id,
                    date: String($0.date.prefix(10)),
                    name: $0.displayName,
                    amount: $0.dollars,
                    category: $0.isIncome ? SpendCategory.income.rawValue : mapPlaidCategory($0.category),
                    isIncome: $0.isIncome
                )
            }
        }
        return data.transactions.filter { inRange($0.date, start: range.start, end: range.end) }.map {
            LedgerRow(id: $0.id, date: $0.date, name: $0.description, amount: $0.amount, category: $0.category, isIncome: $0.isIncome)
        }
    }

    private var balances: some View {
        VStack(alignment: .leading, spacing: 10) {
            NightKicker(text: "Balances")
            if plaid.isConnected, !plaid.accounts.isEmpty {
                ForEach(plaid.accounts) { account in
                    HStack {
                        Text(account.title)
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer()
                        if let balance = account.displayBalance {
                            Text((account.isLiability ? "−" : "") + formatDollars(abs(balance)))
                                .foregroundStyle(account.isLiability || balance < 0 ? Theme.coral : Theme.text)
                        } else {
                            Text("—").foregroundStyle(Theme.dim)
                        }
                    }
                    .font(.system(size: 15))
                }
            } else {
                Text("Connect a bank to see live balances here.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
            }
            if plaid.isLoading {
                NightKicker(text: "Refreshing bank…")
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private var bankActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = plaid.lastError {
                Text(error).font(.system(size: 13)).foregroundStyle(Theme.coral)
            }
            if plaid.isConnected {
                HStack {
                    Button(plaid.isLoading ? "Refreshing…" : "Refresh") {
                        Task { await plaid.refresh(api: session.api) }
                    }
                    .disabled(plaid.isLoading)
                    Spacer()
                    Button("Disconnect") {
                        Task { await plaid.disconnect() }
                    }
                }
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.lime)
            } else {
                Text("Connect Chase (or another bank) to import balances.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
                NightButton(
                    label: plaid.isConnecting ? "Opening Plaid…" : "Connect bank",
                    enabled: !plaid.isConnecting
                ) {
                    Task { await plaid.connect(api: session.api, presenter: presenter) }
                }
            }
        }
        .padding(20)
    }

    private func financeRead(spent: Double, income: Double, over: Bool, data: AppData, period: [LedgerRow]) -> String {
        var loudest: SpendCategory?
        var loudestGap = 0.0
        for cat in SpendCategory.allCases where cat != .income {
            let spend = period.reduce(0.0) { acc, tx in
                !tx.isIncome && tx.category == cat.rawValue ? acc + tx.amount : acc
            }
            let limit = data.budgets.first(where: { $0.category == cat.rawValue })?.monthlyLimit ?? 0
            let gap = spend - limit
            if limit > 0 && gap > loudestGap {
                loudestGap = gap
                loudest = cat
            }
        }
        if let loudest {
            return "\(loudest.label) is driving the overage. Cap it and the month can still land near plan."
        }
        if spent > income && income > 0 {
            return "Outgo is ahead of income this period. Add a limit on the loudest category."
        }
        return "Set category limits so Guardian can rank what’s actually loud."
    }

    private var addSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            NightKicker(text: "New transaction")
            Toggle("Income", isOn: $isIncome).tint(Theme.lime).foregroundStyle(Theme.text)
            NightField(title: "Amount", text: $amount, keyboard: .decimalPad)
            NightField(title: "Description", text: $description)
            Picker("Category", selection: $category) {
                ForEach(SpendCategory.allCases) { cat in
                    Text(cat.label).tag(cat)
                }
            }
            .tint(Theme.lime)
            if !store.data.customCategories.isEmpty {
                Text("Custom: \(store.data.customCategories.map(\.label).joined(separator: ", "))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
            NightAction(label: "Save", enabled: Double(amount) != nil) {
                guard let value = Double(amount), value > 0 else { return }
                Task {
                    await store.addTransaction(
                        amount: value,
                        description: description,
                        category: isIncome ? SpendCategory.income.rawValue : category.rawValue,
                        date: dateKey(),
                        isIncome: isIncome
                    )
                }
                amount = ""
                description = ""
                showAdd = false
            }
            Spacer()
        }
        .padding(24)
        .background(Theme.bg)
    }
}
