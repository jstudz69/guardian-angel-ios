import SwiftUI

struct FinanceView: View {
    var onOpenProfile: () -> Void

    @Environment(AppDataStore.self) private var store
    @Environment(SessionStore.self) private var session
    @Environment(PlaidStore.self) private var plaid
    @State private var presenter = AuthPresenter()
    @State private var showAdd = false
    @State private var showManage = false
    @State private var amount = ""
    @State private var description = ""
    @State private var category = SpendCategory.uncategorized.rawValue
    @State private var isIncome = false
    @State private var selectedCategory: String?
    @State private var expandedCategories: Set<String> = []
    @State private var balancesOpen = true
    @State private var categoriesOpen = true
    @State private var rulesOpen = true
    @State private var recentOpen = true
    @State private var recurringOpen = true
    @State private var splitEvent: LedgerRow?
    @State private var newCategoryName = ""
    @State private var newCategoryLimit = ""
    @State private var limitDrafts: [String: String] = [:]
    @State private var rulePattern = ""
    @State private var ruleCategory = SpendCategory.uncategorized.rawValue

    private var range: (start: String, end: String) { lastNDaysRange(30) }

    var body: some View {
        let data = store.data
        let period = ledger(data: data)
        let allEvents = events(data: data)
        let spent = period.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let income = period.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        let budgetTotal = data.budgets.reduce(0) { $0 + $1.monthlyLimit }
        let pct = budgetTotal > 0 ? (spent / budgetTotal) * 100 : 0
        let filled = budgetTotal > 0 ? min(10, Int((pct / 10).rounded(.down))) : 0
        let over = budgetTotal > 0 && spent > budgetTotal
        let options = CategoryEngine.options(custom: data.customCategories)
        let subscriptions = CategoryEngine.detectRecurring(allEvents, dismissed: data.dismissedRecurring)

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
                    summary(spent: spent, income: income, budgetTotal: budgetTotal, pct: pct, filled: filled, over: over)
                    readBlock(spent: spent, income: income, over: over, data: data, period: period)
                    balances
                    categoryList(options: options, period: period, data: data)
                    subscriptionsBlock(subscriptions)
                    recentBlock(period: period, options: options, data: data)
                    rulesBlock(options: options, data: data)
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
            addSheet(options: options)
                .presentationDetents([.medium])
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showManage) {
            manageSheet
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
        .sheet(item: $splitEvent) { row in
            splitSheet(row, options: options)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
    }

    private func summary(spent: Double, income: Double, budgetTotal: Double, pct: Double, filled: Int, over: Bool) -> some View {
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
                    Text("\(formatDollars(budgetTotal - spent)) vs budget")
                        .foregroundStyle(Theme.coral)
                }
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.dim)
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func readBlock(spent: Double, income: Double, over: Bool, data: AppData, period: [LedgerRow]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            NightKicker(text: "Guardian read", color: Theme.lime)
            Text(financeRead(spent: spent, income: income, over: over, data: data, period: period))
                .font(.system(size: 15))
                .foregroundStyle(Theme.text.opacity(0.82))
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func subscriptionsBlock(_ items: [RecurringCharge]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { recurringOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Subscriptions")
                    Spacer()
                    NightKicker(text: items.isEmpty ? "none" : "\(items.count)")
                    Image(systemName: recurringOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                }
            }
            .buttonStyle(.plain)
            if recurringOpen {
                if items.isEmpty {
                    Text("No recurring subscriptions found yet. Link a bank or log a few repeating charges and Guardian will surface them here.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(items.prefix(12)) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.merchant)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                Text("\(item.cadence) · \(item.count)× · last \(item.lastDate)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.faint)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(formatDollars(item.amount, cents: true))
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(item.hasIncrease ? Theme.coral : Theme.text)
                                if item.hasIncrease, let bump = item.increase {
                                    Text("↑ \(formatDollars(bump, cents: true))\(item.increasePct.map { " · \(Int($0.rounded()))%" } ?? "")")
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.coral)
                                } else {
                                    Text("steady")
                                        .font(TypeScale.kicker)
                                        .foregroundStyle(Theme.dim)
                                }
                            }
                            Button {
                                store.dismissRecurring(id: item.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.quiet)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove from subscriptions")
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                }
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func categoryList(options: [CategoryOption], period: [LedgerRow], data: AppData) -> some View {
        let rows = options
            .map { option -> (CategoryOption, Double, Double) in
                let spend = period.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount(in: option.id) }
                let limit = data.budgets.first { $0.category == option.id }?.monthlyLimit ?? 0
                return (option, spend, limit)
            }
            .filter { $0.1 > 0 || $0.2 > 0 || $0.0.id == SpendCategory.uncategorized.rawValue || $0.0.isCustom }
            .sorted {
                if $0.0.id == SpendCategory.uncategorized.rawValue { return false }
                if $1.0.id == SpendCategory.uncategorized.rawValue { return true }
                return $0.1 > $1.1
            }

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { categoriesOpen.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        NightKicker(text: "Categories")
                        Image(systemName: categoriesOpen ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.dim)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button("Manage") { showManage = true }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.lime)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 6)

            if !categoriesOpen {
                EmptyView()
            } else if !rows.contains(where: { $0.1 > 0 || $0.2 > 0 || $0.0.isCustom }) {
                Text("No categories yet this month")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
                    .padding(20)
            } else {
                ForEach(rows, id: \.0.id) { option, spend, limit in
                    let ratio = limit > 0 ? spend / limit : 0
                    let open = expandedCategories.contains(option.id)
                    let txs = period
                        .filter { !$0.isIncome && $0.amount(in: option.id) > 0 }
                        .sorted { $0.date > $1.date }
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                if open {
                                    expandedCategories.remove(option.id)
                                } else {
                                    expandedCategories.insert(option.id)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(option.label)
                                        .font(.system(size: 17, weight: open || ratio >= 1 ? .medium : .regular))
                                        .foregroundStyle(Theme.text)
                                    Image(systemName: open ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Theme.dim)
                                    Spacer()
                                    if limit > 0 {
                                        Text("\(formatDollars(spend)) ")
                                            .foregroundStyle(Theme.text)
                                        + Text("/ \(formatDollars(limit)) ")
                                            .foregroundStyle(Theme.dim)
                                        + Text("\(Int(ratio * 100))%")
                                            .foregroundStyle(ratio >= 1 ? Theme.coral : ratio >= 0.85 ? Theme.amber : Theme.dim)
                                    } else {
                                        Text(formatDollars(spend)).foregroundStyle(Theme.text)
                                    }
                                }
                                .font(.system(size: 15))
                                if limit > 0 {
                                    NightMeter(pct: ratio * 100, color: ratio >= 1 ? Theme.coral : ratio >= 0.85 ? Theme.amber : Theme.text.opacity(0.35))
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 11)
                            .background(open ? Theme.fill : ratio >= 1 ? Theme.urgentFill : Color.clear)
                            .overlay(alignment: .leading) {
                                if open || ratio >= 1 {
                                    Rectangle().fill(Theme.lime).frame(width: 3)
                                }
                            }
                            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        .buttonStyle(.plain)

                        if open {
                            categoryTransactions(option: option, txs: txs, options: options, data: data)
                        }
                    }
                }
            }
        }
    }

    private func categoryTransactions(option: CategoryOption, txs: [LedgerRow], options: [CategoryOption], data: AppData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if txs.isEmpty {
                Text("No transactions in \(option.label) yet.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            } else {
                ForEach(txs) { tx in
                    FinanceTransactionRow(
                        tx: tx,
                        displayAmount: tx.amount(in: option.id),
                        options: options,
                        custom: data.customCategories,
                        onChange: { next in
                            Task { await store.setTransactionCategory(id: tx.id, category: next, manual: true) }
                        },
                        onSplit: { splitEvent = tx },
                        onApprove: approveCategory(tx)
                    )
                    .padding(.horizontal, 20)
                }
            }
        }
        .background(Theme.fill.opacity(0.35))
    }

    private func approveCategory(_ tx: LedgerRow) -> (() -> Void)? {
        guard tx.decision == .recommended || tx.suggestion != nil else { return nil }
        let category = tx.suggestion ?? tx.category
        return {
            Task { await store.setTransactionCategory(id: tx.id, category: category, manual: true) }
        }
    }

    private func rulesBlock(options: [CategoryOption], data: AppData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { rulesOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Categorization rules")
                    Spacer()
                    NightKicker(text: data.categoryRules.isEmpty ? "none" : "\(data.categoryRules.count)")
                    Image(systemName: rulesOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                }
            }
            .buttonStyle(.plain)
            if rulesOpen {
            NightKicker(text: "Saved rules beat auto-detect")
            Text("Wildcards work: Netflix*, *UBER*, or a merchant fragment.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.faint)
            HStack {
                TextField("Pattern", text: $rulePattern)
                    .padding(10)
                    .background(Theme.fill)
                    .foregroundStyle(Theme.text)
                Menu {
                    ForEach(options) { option in
                        Button(option.label) { ruleCategory = option.id }
                    }
                } label: {
                    Text(categoryLabel(ruleCategory, custom: data.customCategories))
                        .foregroundStyle(Theme.lime)
                        .lineLimit(1)
                }
                Button("Add") {
                    let pattern = rulePattern.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !pattern.isEmpty else { return }
                    Task {
                        await store.upsertCategoryRule(
                            CategoryRule(id: newId(), pattern: pattern, category: ruleCategory)
                        )
                    }
                    rulePattern = ""
                }
                .foregroundStyle(Theme.lime)
            }
            if data.categoryRules.isEmpty {
                Text("No rules yet. Uncategorized stays uncategorized until a rule matches.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
            } else {
                ForEach(data.categoryRules) { rule in
                    HStack {
                        Text(rule.pattern)
                            .foregroundStyle(Theme.text)
                        Text("→ \(categoryLabel(rule.category, custom: data.customCategories))")
                            .foregroundStyle(Theme.faint)
                        Spacer()
                        Button("Delete") {
                            Task { await store.deleteCategoryRule(id: rule.id) }
                        }
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.coral)
                    }
                    .font(.system(size: 14))
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                }
            }
            }
        }
        .padding(20)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func recentBlock(period: [LedgerRow], options: [CategoryOption], data: AppData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { recentOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Recent")
                    Spacer()
                    Image(systemName: recentOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                }
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)
            if recentOpen {
            ForEach(period.sorted { $0.date > $1.date }.prefix(8)) { tx in
                FinanceTransactionRow(
                    tx: tx,
                    options: options,
                    custom: data.customCategories,
                    onChange: { next in
                        Task { await store.setTransactionCategory(id: tx.id, category: next, manual: true) }
                    },
                    onSplit: { splitEvent = tx },
                    onApprove: approveCategory(tx)
                )
            }
            if period.isEmpty {
                Text(plaid.isConnected
                     ? "Bank is linked. Transactions will show once Plaid syncs."
                     : "Connect a bank or log a purchase to start the ledger.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
            }
            }
        }
        .padding(20)
    }

    private func events(data: AppData) -> [MoneyEvent] {
        if plaid.isConnected {
            return plaid.transactions.filter { !$0.pending }.map {
                MoneyEvent(
                    id: $0.id,
                    date: String($0.date.prefix(10)),
                    name: $0.displayName,
                    merchant: $0.merchantName,
                    amount: $0.dollars,
                    isIncome: $0.isIncome,
                    storedCategory: nil,
                    isPlaid: true,
                    plaidCategory: $0.category
                )
            }
        }
        return data.transactions.map {
            MoneyEvent(
                id: $0.id,
                date: $0.date,
                name: $0.description,
                merchant: nil,
                amount: $0.amount,
                isIncome: $0.isIncome,
                storedCategory: $0.category,
                isPlaid: false
            )
        }
    }

    private func ledger(data: AppData) -> [LedgerRow] {
        let all = events(data: data)
        return all
            .filter { inRange($0.date, start: range.start, end: range.end) }
            .map { event in
                let resolution = CategoryEngine.explain(
                    event: event,
                    overrides: data.transactionOverrides,
                    rules: data.categoryRules,
                    history: all
                )
                let allocations = CategoryEngine.allocations(
                    event: event,
                    overrides: data.transactionOverrides,
                    rules: data.categoryRules,
                    splits: data.transactionSplits
                )
                let split = allocations.count > 1
                return LedgerRow(
                    id: event.id,
                    date: event.date,
                    name: event.name,
                    amount: event.amount,
                    category: resolution.category,
                    isIncome: event.isIncome,
                    allocations: allocations,
                    decision: split ? .manual : resolution.decision,
                    suggestion: split ? nil : resolution.suggestion
                )
            }
    }

    private var balances: some View {
        let net = plaid.accounts.reduce(0.0) { total, account in
            let value = account.displayBalance ?? 0
            return total + (account.isLiability ? -abs(value) : value)
        }
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { balancesOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Balances")
                    Spacer()
                    Image(systemName: balancesOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                }
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 4) {
                Text("Net balance")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                Text(formatDollars(net, cents: true))
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(net < 0 ? Theme.coral : Theme.lime)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if balancesOpen {
                if plaid.isConnected, !plaid.accounts.isEmpty {
                    ForEach(plaid.accounts) { account in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(account.title)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                Text((account.subtype ?? account.type).replacingOccurrences(of: "_", with: " "))
                                    .font(TypeScale.kicker)
                                    .foregroundStyle(Theme.dim)
                            }
                            Spacer(minLength: 8)
                            if let balance = account.displayBalance {
                                Text((account.isLiability || balance < 0 ? "−" : "") + formatDollars(abs(balance), cents: true))
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(account.isLiability || balance < 0 ? Theme.coral : Theme.text)
                            } else {
                                Text("—").foregroundStyle(Theme.dim)
                            }
                        }
                        .padding(14)
                        .background(Theme.fill)
                    }
                } else {
                    Text("Connect a bank to see live balances here.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                }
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
        var loudest: String?
        var loudestGap = 0.0
        for option in CategoryEngine.options(custom: data.customCategories) {
            let spend = period.reduce(0.0) { acc, tx in
                tx.isIncome ? acc : acc + tx.amount(in: option.id)
            }
            let limit = data.budgets.first(where: { $0.category == option.id })?.monthlyLimit ?? 0
            let gap = spend - limit
            if limit > 0 && gap > loudestGap {
                loudestGap = gap
                loudest = option.label
            }
        }
        if let loudest {
            return "\(loudest) is driving the overage. Cap it and the month can still land near plan."
        }
        if spent > income && income > 0 {
            return "Outgo is ahead of income this period. Set a limit in Manage."
        }
        let uncategorized = period.filter { !$0.isIncome && $0.amount(in: SpendCategory.uncategorized.rawValue) > 0 }.count
        if uncategorized > 0 {
            return "\(uncategorized) charge\(uncategorized == 1 ? "" : "s") landed in Uncategorized. Add a rule or switch the category from the list."
        }
        return "Set category limits in Manage so Guardian can rank what’s actually loud."
    }

    private func addSheet(options: [CategoryOption]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            NightKicker(text: "New transaction")
            Toggle("Income", isOn: $isIncome).tint(Theme.lime).foregroundStyle(Theme.text)
            NightField(title: "Amount", text: $amount, keyboard: .decimalPad)
            NightField(title: "Description", text: $description)
            if !isIncome {
                Menu {
                    ForEach(options) { option in
                        Button(option.label) { category = option.id }
                    }
                } label: {
                    HStack {
                        Text("Category")
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        Text(categoryLabel(category, custom: store.data.customCategories))
                            .foregroundStyle(Theme.lime)
                    }
                }
            }
            NightAction(label: "Save", enabled: Double(amount) != nil) {
                guard let value = Double(amount), value > 0 else { return }
                Task {
                    await store.addTransaction(
                        amount: value,
                        description: description,
                        category: isIncome ? SpendCategory.income.rawValue : category,
                        date: dateKey(),
                        isIncome: isIncome
                    )
                }
                amount = ""
                description = ""
                category = SpendCategory.uncategorized.rawValue
                showAdd = false
            }
            Spacer()
        }
        .padding(24)
        .background(Theme.bg)
    }

    private var manageSheet: some View {
        let options = CategoryEngine.options(custom: store.data.customCategories, includeIncome: false)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                NightKicker(text: "Categories")
                Spacer()
                Button("CLOSE") { showManage = false }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.muted)
            }
            Text("Add a category and its monthly limit together. Change limits here.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            NightField(title: "New category", text: $newCategoryName)
            HStack {
                NightField(title: "Monthly limit", text: $newCategoryLimit, keyboard: .decimalPad)
                Button("Add") { addManagedCategory() }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.bg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Theme.lime)
            }
            if let error = store.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.coral)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(options) { option in
                        let current = store.data.budgets.first { $0.category == option.id }?.monthlyLimit ?? 0
                        HStack(spacing: 8) {
                            Text(option.label)
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            TextField("Limit", text: limitDraft(option.id, current: current))
                                .keyboardType(.decimalPad)
                                .padding(10)
                                .background(Theme.fill)
                                .foregroundStyle(Theme.text)
                                .frame(width: 88)
                            Button("Save") {
                                guard let value = Double(limitDrafts[option.id] ?? ""), value > 0 else { return }
                                Task { await store.addBudget(category: option.id, monthlyLimit: value) }
                            }
                            .font(TypeScale.kicker)
                            .foregroundStyle(Theme.lime)
                            if option.canDelete {
                                Button("Delete") {
                                    Task {
                                        await store.deleteCustomCategory(id: option.id)
                                        if selectedCategory == option.id {
                                            selectedCategory = SpendCategory.uncategorized.rawValue
                                        }
                                    }
                                }
                                .font(TypeScale.kicker)
                                .foregroundStyle(Theme.coral)
                            }
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                }
            }
        }
        .padding(24)
        .background(Theme.bg)
    }

    private func limitDraft(_ id: String, current: Double) -> Binding<String> {
        Binding(
            get: { limitDrafts[id] ?? (current > 0 ? String(format: "%g", current) : "") },
            set: { limitDrafts[id] = $0 }
        )
    }

    private func addManagedCategory() {
        let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard let value = Double(newCategoryLimit), value > 0 else {
            store.lastError = "Add a monthly limit with the category."
            return
        }
        Task {
            let created = await store.addCustomCategory(label: name)
            guard created, let match = store.data.customCategories.first(where: { $0.label.caseInsensitiveCompare(name) == .orderedSame }) else { return }
            await store.addBudget(category: match.id, monthlyLimit: value)
            newCategoryName = ""
            newCategoryLimit = ""
        }
    }

    private func splitSheet(_ row: LedgerRow, options: [CategoryOption]) -> some View {
        SplitTransactionSheet(
            row: row,
            options: options,
            custom: store.data.customCategories,
            onSave: { allocations in
                Task { await store.setTransactionSplit(id: row.id, allocations: allocations) }
                splitEvent = nil
            },
            onCancel: { splitEvent = nil }
        )
    }
}

private struct LedgerRow: Identifiable {
    var id: String
    var date: String
    var name: String
    var amount: Double
    var category: String
    var isIncome: Bool
    var allocations: [(category: String, amount: Double)] = []
    var decision: CategoryDecision = .stored
    var suggestion: String? = nil

    func amount(in category: String) -> Double {
        if allocations.isEmpty { return self.category == category ? amount : 0 }
        return allocations.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
    }

    var isSplit: Bool { allocations.count > 1 }
}

private struct FinanceTransactionRow: View {
    var tx: LedgerRow
    var displayAmount: Double? = nil
    var options: [CategoryOption]
    var custom: [CustomCategory]
    var onChange: (String) -> Void
    var onSplit: () -> Void
    var onApprove: (() -> Void)? = nil

    private var suggestionText: String? {
        if tx.decision == .recommended { return "Suggested" }
        if let suggestion = tx.suggestion {
            return "Suggested · \(categoryLabel(suggestion, custom: custom))"
        }
        return nil
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tx.name.isEmpty ? categoryLabel(tx.category, custom: custom) : tx.name)
                    .foregroundStyle(Theme.text)
                Text(tx.isSplit ? "\(tx.date) · split" : tx.date)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
                if let suggestionText {
                    HStack(spacing: 8) {
                        Text(suggestionText)
                            .foregroundStyle(Theme.amber)
                        Button("Approve") { onApprove?() }
                            .foregroundStyle(Theme.lime)
                    }
                    .font(TypeScale.kicker)
                }
            }
            Spacer(minLength: 8)
            if !tx.isIncome {
                Menu {
                    ForEach(options) { option in
                        Button(option.label) { onChange(option.id) }
                    }
                    Divider()
                    Button("Split…") { onSplit() }
                } label: {
                    Text(tx.isSplit ? "Split" : categoryLabel(tx.category, custom: custom))
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.lime)
                        .lineLimit(1)
                }
            }
            Text((tx.isIncome ? "+" : "−") + formatDollars(displayAmount ?? tx.amount, cents: true))
                .foregroundStyle(tx.isIncome ? Theme.lime : Theme.text)
        }
        .font(.system(size: 15))
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

private struct SplitLine: Identifiable {
    var id: String
    var category: String
    var amount: String
}

private struct SplitTransactionSheet: View {
    var row: LedgerRow
    var options: [CategoryOption]
    var custom: [CustomCategory]
    var onSave: ([CategoryAllocation]) -> Void
    var onCancel: () -> Void

    @State private var lines: [SplitLine]

    init(
        row: LedgerRow,
        options: [CategoryOption],
        custom: [CustomCategory],
        onSave: @escaping ([CategoryAllocation]) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.row = row
        self.options = options
        self.custom = custom
        self.onSave = onSave
        self.onCancel = onCancel
        let existing = row.allocations.filter { $0.amount > 0 }
        if existing.count >= 2 {
            _lines = State(initialValue: existing.map {
                SplitLine(id: newId(), category: $0.category, amount: String(format: "%.2f", $0.amount))
            })
        } else {
            _lines = State(initialValue: [
                SplitLine(id: newId(), category: row.category, amount: String(format: "%.2f", row.amount / 2)),
                SplitLine(
                    id: newId(),
                    category: options.first { $0.id != row.category }?.id ?? SpendCategory.other.rawValue,
                    amount: String(format: "%.2f", row.amount / 2)
                )
            ])
        }
    }

    private var parsed: [CategoryAllocation] {
        lines.compactMap { line in
            guard let value = Double(line.amount), value > 0 else { return nil }
            return CategoryAllocation(id: line.id, category: line.category, amount: value)
        }
    }

    private var allocated: Double { parsed.reduce(0) { $0 + $1.amount } }
    private var remaining: Double { row.amount - allocated }
    private var canSave: Bool { parsed.count >= 2 && abs(remaining) < 0.05 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NightKicker(text: "Split transaction")
            Text(row.name)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.text)
            HStack {
                Text("Total \(formatDollars(row.amount, cents: true))")
                Spacer()
                Text(abs(remaining) < 0.05 ? "Balanced" : "Left \(formatDollars(remaining, cents: true))")
                    .foregroundStyle(canSave ? Theme.lime : Theme.coral)
            }
            .font(TypeScale.kicker)
            .foregroundStyle(Theme.dim)

            ForEach($lines) { $line in
                HStack {
                    Menu {
                        ForEach(options) { option in
                            Button(option.label) { line.category = option.id }
                        }
                    } label: {
                        Text(categoryLabel(line.category, custom: custom))
                            .foregroundStyle(Theme.lime)
                    }
                    TextField("Amount", text: $line.amount)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                    if lines.count > 2 {
                        Button("×") {
                            lines.removeAll { $0.id == line.id }
                        }
                        .foregroundStyle(Theme.coral)
                    }
                }
            }

            HStack {
                Button("Add category") {
                    let next = options.first { option in !lines.contains { $0.category == option.id } }?.id ?? SpendCategory.other.rawValue
                    lines.append(SplitLine(id: newId(), category: next, amount: remaining > 0 ? String(format: "%.2f", remaining) : "0"))
                }
                .foregroundStyle(Theme.lime)
                Spacer()
                Button("Even split") {
                    let share = row.amount / Double(max(lines.count, 1))
                    lines = lines.map { SplitLine(id: $0.id, category: $0.category, amount: String(format: "%.2f", share)) }
                }
                .foregroundStyle(Theme.lime)
            }
            .font(TypeScale.kicker)

            NightAction(label: "Save split", enabled: canSave) { onSave(parsed) }
            Button("Cancel", action: onCancel)
                .font(TypeScale.kicker)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
            Spacer()
        }
        .padding(24)
        .background(Theme.bg)
    }
}
