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
    @State private var expandedBudget: String?
    @State private var balancesOpen = true
    @State private var rulesOpen = true
    @State private var summaryOpen = true
    @State private var readOpen = true
    @State private var budgetsOpen = true
    @State private var recentOpen = true
    @State private var recurringOpen = true
    @State private var splitEvent: LedgerRow?
    @State private var newCategoryName = ""
    @State private var newCategoryLimit = ""
    @State private var limitDrafts: [String: String] = [:]
    @State private var savedLimitIds: Set<String> = []
    @State private var rulePattern = ""
    @State private var ruleCategory = SpendCategory.uncategorized.rawValue

    private var range: (start: String, end: String) { lastNDaysRange(30) }

    var body: some View {
        let data = store.data
        let allEvents = events(data: data)
        let period = ledger(events: allEvents, data: data)
        let spent = period.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        let income = period.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        let budgetTotal = data.budgets.reduce(0) { $0 + $1.monthlyLimit }
        let over = budgetTotal > 0 && spent > budgetTotal
        let options = CategoryEngine.options(custom: data.customCategories)
        let subscriptions = CategoryEngine.detectRecurring(allEvents, dismissed: data.dismissedRecurring)
        let tiles = budgetTiles(options: options, period: period, data: data)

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
                VStack(alignment: .leading, spacing: 12) {
                    if let error = plaid.lastError, !error.isEmpty {
                        Text(error)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.coral)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .instrumentCard()
                    }
                    summary(spent: spent, income: income, budgetTotal: budgetTotal, over: over, tiles: tiles, awaitingBank: awaitingBank)
                        .instrumentCard()
                    readBlock(spent: spent, income: income, over: over, data: data, period: period)
                        .instrumentCard()
                    budgetsGrid(tiles, options: options, data: data)
                        .instrumentCard()
                    balances
                        .instrumentCard()
                    subscriptionsBlock(subscriptions)
                        .instrumentCard()
                    recentBlock(period: period, options: options, data: data)
                        .instrumentCard()
                    rulesBlock(options: options, data: data)
                        .instrumentCard()
                    bankActions
                        .instrumentCard()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 108)
            }
            .refreshable {
                await store.refresh()
                await plaid.refresh(api: session.api)
            }
        }
        .task {
            guard plaid.isConnected, plaid.transactions.isEmpty else { return }
            await plaid.refresh(api: session.api)
        }
        .background(Theme.bg)
        .sheet(isPresented: $showAdd) {
            addSheet(options: options)
                .presentationDetents([.medium, .large])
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

    private var awaitingBank: Bool {
        plaid.isConnected && plaid.transactions.isEmpty && store.data.transactions.isEmpty
    }

    private func summary(spent: Double, income: Double, budgetTotal: Double, over: Bool, tiles: [BudgetTile], awaitingBank: Bool) -> some View {
        let left = budgetTotal - spent
        return VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { summaryOpen.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    NightKicker(text: "Left to spend · \(monthLabel())")
                    Spacer()
                    Text("\(daysLeftInMonth()) days left")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                    sectionChevron(summaryOpen)
                }
            }
            .buttonStyle(.plain)
            if summaryOpen {
            if awaitingBank {
                Text(plaid.isLoading ? "Syncing…" : "—")
                    .font(.system(size: 56, weight: .medium))
                    .tracking(-1.5)
                    .foregroundStyle(Theme.muted)
                Text(plaid.isLoading ? "Pulling balances and the last 30 days from your bank." : "Bank is linked, but no transactions have arrived yet.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.muted)
            } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(formatDollars(left))
                    .font(.system(size: 56, weight: .medium))
                    .tracking(-1.5)
                    .foregroundStyle(left < 0 ? Theme.coral : Theme.lime)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(budgetTotal > 0 ? "of \(formatDollars(budgetTotal))" : "no budget set")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.muted)
            }
            BudgetSpectrumBar(
                segments: tiles.filter(\.hasLimit).map { tile in
                    SpectrumSegment(
                        id: tile.id,
                        label: tile.label,
                        limit: tile.limit,
                        ratio: tile.ratio,
                        color: tile.spectrumColor
                    )
                },
                expandedId: expandedBudget,
                onSelect: toggleBudget
            )
            Text("spent \(formatDollars(spent)) · earned \(formatDollars(income)) · net \(formatDollars(income - spent))")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.dim)
            }
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func readBlock(spent: Double, income: Double, over: Bool, data: AppData, period: [LedgerRow]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { readOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Guardian read", color: Theme.lime)
                    Spacer()
                    sectionChevron(readOpen)
                }
            }
            .buttonStyle(.plain)
            if readOpen {
            Text(financeRead(spent: spent, income: income, over: over, data: data, period: period))
                .font(.system(size: 15))
                .foregroundStyle(Theme.text.opacity(0.82))
            }
        }
        .padding(20)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func budgetsGrid(_ tiles: [BudgetTile], options: [CategoryOption], data: AppData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { budgetsOpen.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        NightKicker(text: "Category envelopes")
                        sectionChevron(budgetsOpen)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button("Manage") { showManage = true }
                    .buttonStyle(.plain)
                    .font(TypeScale.kicker)
                    .tracking(1.3)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.lime)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 10)

            if budgetsOpen {
                if tiles.isEmpty {
                    Text("No categories yet this month")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                        .padding(20)
                } else {
                    VStack(spacing: 1) {
                        ForEach(budgetGridRows(tiles)) { row in
                            budgetGridRow(row, options: options, data: data)
                        }
                    }
                    .background(Theme.hairline)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                }
            }
        }
    }

    @ViewBuilder
    private func budgetGridRow(_ row: BudgetGridRow, options: [CategoryOption], data: AppData) -> some View {
        switch row {
        case let .pair(left, right):
            HStack(alignment: .top, spacing: 1) {
                collapsedBudgetTile(left)
                if let right {
                    collapsedBudgetTile(right)
                } else {
                    Theme.bg.frame(maxWidth: .infinity)
                }
            }
        case let .expanded(tile):
            expandedBudgetTile(tile, options: options, data: data)
        }
    }

    private func collapsedBudgetTile(_ tile: BudgetTile) -> some View {
        Button {
            toggleBudget(tile.id)
        } label: {
            budgetTileHeader(tile, open: false)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(Theme.bg)
        .accessibilityLabel("\(tile.label), \(tile.pctLabel), \(tile.amountText) \(tile.subline)")
    }

    private func expandedBudgetTile(_ tile: BudgetTile, options: [CategoryOption], data: AppData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                toggleBudget(tile.id)
            } label: {
                budgetTileHeader(tile, open: true)
            }
            .buttonStyle(.plain)

            HStack(alignment: .firstTextBaseline) {
                Text(tile.listHead)
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(Theme.faint)
                Spacer()
                Text(tile.spendLimitText)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            if tile.transactions.isEmpty {
                Text("No transactions in \(tile.label) yet.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            } else if tile.transactions.count > 5 {
                ScrollView {
                    budgetTransactions(tile, options: options, data: data)
                }
                .frame(height: 322)
                .scrollIndicators(.hidden)
                Text("SCROLL FOR \(tile.transactions.count - 5) MORE")
                    .font(.system(size: 9, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(Theme.dim)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            } else {
                budgetTransactions(tile, options: options, data: data)
                    .padding(.bottom, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "1C1F19") ?? Theme.bg)
        .overlay(alignment: .top) { Rectangle().fill(Theme.lime).frame(height: 2) }
    }

    private func budgetTileHeader(_ tile: BudgetTile, open: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(tile.label)
                    .font(.system(size: open ? 15 : 13))
                    .foregroundStyle(open ? Theme.text : Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(tile.pctLabel.isEmpty ? (open ? "▴" : "▾") : "\(tile.pctLabel) \(open ? "▴" : "▾")")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(tile.pctColor)
                    .fixedSize()
            }
            Text(tile.amountText)
                .font(.system(size: 24, weight: .medium))
                .tracking(-0.5)
                .foregroundStyle(tile.amountColor)
            Text(tile.subline)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.dim)
            BudgetMeter(ratio: tile.meterRatio, color: tile.meterColor)
        }
        .padding(.top, 14)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func budgetTransactions(_ tile: BudgetTile, options: [CategoryOption], data: AppData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(tile.transactions) { tx in
                FinanceTransactionRow(
                    tx: tx,
                    displayAmount: tx.amount(in: tile.id),
                    options: options,
                    custom: data.customCategories,
                    onChange: { next in
                        Task { await store.setTransactionCategory(id: tx.id, category: next, manual: true) }
                    },
                    onSplit: { splitEvent = tx },
                    onApprove: approveCategory(tx)
                )
            }
        }
        .padding(.horizontal, 16)
    }

    private func toggleBudget(_ id: String) {
        withAnimation(.easeInOut(duration: 0.18)) {
            expandedBudget = expandedBudget == id ? nil : id
        }
    }

    private func subscriptionsBlock(_ items: [RecurringCharge]) -> some View {
        let monthly = items.reduce(0) { $0 + $1.amount }
        let summary = items.isEmpty ? "none" : "\(items.count) · \(formatDollars(monthly, cents: true))/mo"
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { recurringOpen.toggle() }
            } label: {
                HStack {
                    NightKicker(text: "Subscriptions")
                    Spacer()
                    Text(summary)
                        .font(.system(size: 11, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(Theme.faint)
                    sectionChevron(recurringOpen)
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
                    sectionChevron(rulesOpen)
                }
            }
            .buttonStyle(.plain)
            if rulesOpen {
                Text("Saved rules beat auto-detect. Wildcards work: Netflix*, *UBER*, or a merchant fragment.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
                HStack(spacing: 2) {
                    TextField("Pattern", text: $rulePattern)
                        .padding(10)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                    Menu {
                        ForEach(options) { option in
                            Button(option.label) { ruleCategory = option.id }
                        }
                    } label: {
                        Text("\(categoryLabel(ruleCategory, custom: data.customCategories)) ▾")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.lime)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .frame(maxWidth: 120)
                            .background(Theme.text.opacity(0.06))
                    }
                    Button {
                        let pattern = rulePattern.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !pattern.isEmpty else { return }
                        Task {
                            await store.upsertCategoryRule(
                                CategoryRule(id: newId(), pattern: pattern, category: ruleCategory)
                            )
                        }
                        rulePattern = ""
                    } label: {
                        Text("Add")
                            .font(TypeScale.kicker)
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Theme.lime)
                            .foregroundStyle(Theme.bg)
                    }
                    .buttonStyle(.plain)
                }
                if data.categoryRules.isEmpty {
                    Text("No rules yet. Uncategorized stays uncategorized until a rule matches.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                } else {
                    ForEach(data.categoryRules) { rule in
                        HStack {
                            Text(rule.pattern)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(Theme.text)
                            Text("→ \(categoryLabel(rule.category, custom: data.customCategories))")
                                .foregroundStyle(Theme.faint)
                            Spacer()
                            Button("Delete") {
                                Task { await store.deleteCategoryRule(id: rule.id) }
                            }
                            .font(TypeScale.kicker)
                            .textCase(.uppercase)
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
                    sectionChevron(recentOpen)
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
                    Text(emptyLedgerCopy)
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(20)
    }

    private var emptyLedgerCopy: String {
        if plaid.isLoading { return "Syncing your bank…" }
        if plaid.lastError != nil { return "Bank sync didn’t finish. Pull down to try again." }
        if plaid.isConnected { return "No posted transactions in the last 30 days." }
        return "Connect a bank or log a purchase to start the ledger."
    }

    private func events(data: AppData) -> [MoneyEvent] {
        let bank: [MoneyEvent] = plaid.isConnected
            ? plaid.transactions.filter { !$0.pending }.map {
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
            : []
        let manual = data.transactions.map {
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
        return bank + manual
    }

    private func ledger(events all: [MoneyEvent], data: AppData) -> [LedgerRow] {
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
                    sectionChevron(balancesOpen)
                }
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 4) {
                Text("Net balance")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                Text(plaid.accounts.isEmpty ? "—" : formatDollars(net, cents: true))
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(plaid.accounts.isEmpty ? Theme.muted : (net < 0 ? Theme.coral : Theme.lime))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if balancesOpen {
                if plaid.isConnected, plaid.accounts.isEmpty {
                    Text(plaid.isLoading ? "Syncing balances…" : "Balances will show after the bank sync finishes.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                } else if plaid.isConnected, !plaid.accounts.isEmpty {
                    VStack(spacing: 2) {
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
                            .background(Theme.text.opacity(0.06))
                        }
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

    private func sectionChevron(_ open: Bool) -> some View {
        Text(open ? "▴" : "▾")
            .font(.system(size: 10))
            .foregroundStyle(Theme.dim)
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

    private func budgetTiles(options: [CategoryOption], period: [LedgerRow], data: AppData) -> [BudgetTile] {
        let known = options.map { option -> BudgetTile in
            let transactions = period
                .filter { !$0.isIncome && $0.amount(in: option.id) > 0 }
                .sorted { $0.date > $1.date }
            let spend = transactions.reduce(0) { $0 + $1.amount(in: option.id) }
            let limit = data.budgets.first { $0.category == option.id }?.monthlyLimit ?? 0
            return BudgetTile(
                id: option.id,
                label: option.label,
                spend: spend,
                limit: limit,
                isUncategorized: option.id == SpendCategory.uncategorized.rawValue,
                isCustom: option.isCustom,
                transactions: transactions
            )
        }
        let listed = Set(known.map(\.id))
        let extras = data.budgets
            .filter { $0.monthlyLimit > 0 && !listed.contains($0.category) }
            .map { budget -> BudgetTile in
                let transactions = period
                    .filter { !$0.isIncome && $0.amount(in: budget.category) > 0 }
                    .sorted { $0.date > $1.date }
                let spend = transactions.reduce(0) { $0 + $1.amount(in: budget.category) }
                return BudgetTile(
                    id: budget.category,
                    label: categoryLabel(budget.category, custom: data.customCategories),
                    spend: spend,
                    limit: budget.monthlyLimit,
                    isUncategorized: false,
                    isCustom: true,
                    transactions: transactions
                )
            }
        return (known + extras)
            .filter { $0.spend > 0 || $0.limit > 0 || $0.isUncategorized || $0.isCustom }
            .sorted { lhs, rhs in
                if lhs.isUncategorized != rhs.isUncategorized { return !lhs.isUncategorized }
                if lhs.spend != rhs.spend { return lhs.spend > rhs.spend }
                return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
            }
    }

    /// Keeps two tiles per row. An open budget becomes a full-width row, and the
    /// following tile slides into the open slot so the grid does not leave a gap.
    private func budgetGridRows(_ tiles: [BudgetTile]) -> [BudgetGridRow] {
        guard let openId = expandedBudget, let openIndex = tiles.firstIndex(where: { $0.id == openId }) else {
            return pairTiles(tiles)
        }
        var rows: [BudgetGridRow] = []
        var pending: BudgetTile?
        var skip = Set<Int>()
        var index = 0
        while index < tiles.count {
            if skip.contains(index) {
                index += 1
                continue
            }
            let tile = tiles[index]
            if index == openIndex {
                if let held = pending {
                    if let partner = ((index + 1)..<tiles.count).first(where: { !skip.contains($0) }) {
                        rows.append(.pair(held, tiles[partner]))
                        skip.insert(partner)
                    } else {
                        rows.append(.pair(held, nil))
                    }
                    pending = nil
                }
                rows.append(.expanded(tile))
                index += 1
                continue
            }
            if let held = pending {
                rows.append(.pair(held, tile))
                pending = nil
            } else {
                pending = tile
            }
            index += 1
        }
        if let pending {
            rows.append(.pair(pending, nil))
        }
        return rows
    }

    private func pairTiles(_ tiles: [BudgetTile]) -> [BudgetGridRow] {
        var rows: [BudgetGridRow] = []
        var index = 0
        while index < tiles.count {
            let next = index + 1 < tiles.count ? tiles[index + 1] : nil
            rows.append(.pair(tiles[index], next))
            index += next == nil ? 1 : 2
        }
        return rows
    }

    private func addSheet(options: [CategoryOption]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sheetHandle
            HStack {
                NightKicker(text: "New transaction")
                Spacer()
                Button("CLOSE") { showAdd = false }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 2) {
                sheetModeButton("Expense", on: !isIncome) { isIncome = false }
                sheetModeButton("Income", on: isIncome) { isIncome = true }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("$")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(Theme.faint)
                TextField("0.00", text: $amount)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .tint(Theme.lime)
            }
            .padding(.bottom, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairlineStrong).frame(height: 1) }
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
                        Text("\(categoryLabel(category, custom: store.data.customCategories)) ▾")
                            .foregroundStyle(Theme.lime)
                    }
                    .font(.system(size: 15))
                    .padding(14)
                    .background(Theme.fill)
                }
            }
            NightAction(label: "Save", enabled: (Double(amount) ?? 0) > 0) {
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
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 24)
        .background(Theme.bg)
    }

    private func sheetModeButton(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(TypeScale.kicker)
                .tracking(0.8)
                .textCase(.uppercase)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(on ? Theme.bg : Theme.muted)
                .background(on ? Theme.lime : Theme.fill)
        }
        .buttonStyle(.plain)
    }

    private var sheetHandle: some View {
        Rectangle()
            .fill(Theme.hairlineStrong)
            .frame(width: 36, height: 4)
            .frame(maxWidth: .infinity)
    }

    private var manageSheet: some View {
        let options = CategoryEngine.options(custom: store.data.customCategories, includeIncome: false)
        let allocated = store.data.budgets.reduce(0) { $0 + $1.monthlyLimit }
        return VStack(alignment: .leading, spacing: 16) {
            sheetHandle
            HStack {
                NightKicker(text: "Budget limits")
                Spacer()
                Button("CLOSE") { showManage = false }
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Add a category and its monthly limit together.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Text("\(formatDollars(allocated)) / mo allocated")
                    .font(TypeScale.kicker)
                    .foregroundStyle(Theme.lime)
                    .fixedSize()
            }
            HStack(spacing: 2) {
                TextField("New category", text: $newCategoryName)
                    .padding(12)
                    .background(Theme.fill)
                    .foregroundStyle(Theme.text)
                    .tint(Theme.lime)
                TextField("Limit", text: $newCategoryLimit)
                    .keyboardType(.decimalPad)
                    .padding(12)
                    .frame(width: 84)
                    .background(Theme.fill)
                    .foregroundStyle(Theme.text)
                    .tint(Theme.lime)
                Button {
                    addManagedCategory()
                } label: {
                    Text("Add")
                        .font(TypeScale.kicker)
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .padding(.horizontal, 14)
                        .frame(maxHeight: .infinity)
                        .background(Theme.lime)
                        .foregroundStyle(Theme.bg)
                }
                .buttonStyle(.plain)
            }
            .frame(height: 46)
            if let error = store.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.coral)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(options) { option in
                        let current = store.data.budgets.first { $0.category == option.id }?.monthlyLimit ?? 0
                        let saved = savedLimitIds.contains(option.id)
                        HStack(spacing: 10) {
                            Text(option.label)
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text("$")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(Theme.faint)
                            TextField("—", text: limitDraft(option.id, current: current))
                                .keyboardType(.decimalPad)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(Theme.fill)
                                .foregroundStyle(Theme.text)
                                .tint(Theme.lime)
                                .frame(width: 84)
                            Button(saved ? "Saved" : "Save") {
                                let draft = limitDrafts[option.id] ?? (current > 0 ? String(format: "%g", current) : "")
                                guard let value = Double(draft), value > 0 else { return }
                                savedLimitIds.insert(option.id)
                                Task { await store.addBudget(category: option.id, monthlyLimit: value) }
                            }
                            .font(TypeScale.kicker)
                            .textCase(.uppercase)
                            .foregroundStyle(saved ? Theme.faint : Theme.lime)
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
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.coral)
                            }
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 24)
        .background(Theme.bg)
    }

    private func limitDraft(_ id: String, current: Double) -> Binding<String> {
        Binding(
            get: { limitDrafts[id] ?? (current > 0 ? String(format: "%g", current) : "") },
            set: {
                limitDrafts[id] = $0
                savedLimitIds.remove(id)
            }
        )
    }

    private func addManagedCategory() {
        let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard let value = Double(newCategoryLimit), value > 0 else {
            store.lastError = "Add a monthly limit with the category."
            return
        }
        store.lastError = nil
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

private struct BudgetTile: Identifiable {
    var id: String
    var label: String
    var spend: Double
    var limit: Double
    var isUncategorized: Bool
    var isCustom: Bool
    var transactions: [LedgerRow]

    var hasLimit: Bool { limit > 0 }
    var ratio: Double { hasLimit ? spend / limit : 0 }
    var over: Bool { hasLimit && ratio >= 1 }
    var close: Bool { hasLimit && ratio >= 0.85 && ratio < 1 }

    var pctLabel: String {
        if isUncategorized { return "SORT" }
        guard hasLimit else { return "" }
        return "\(Int(ratio * 100))%"
    }

    var pctColor: Color {
        if isUncategorized { return Theme.amber }
        if over { return Theme.coral }
        if close { return Theme.amber }
        return Theme.dim
    }

    var amountText: String {
        if isUncategorized || !hasLimit { return formatDollars(spend) }
        return formatDollars(abs(limit - spend))
    }

    var amountColor: Color {
        if isUncategorized { return Theme.amber }
        if over { return Theme.coral }
        return Theme.text
    }

    var subline: String {
        if isUncategorized { return "\(transactions.count) unsorted" }
        guard hasLimit else { return "no limit" }
        if limit - spend >= 0 { return "left of \(formatDollars(limit))" }
        return "over \(formatDollars(limit))"
    }

    var meterRatio: Double { isUncategorized ? 0 : ratio }
    var meterColor: Color {
        if over { return Theme.coral }
        if close { return Theme.amber }
        return Theme.text.opacity(0.35)
    }

    var spectrumColor: Color {
        if over { return Theme.coral }
        if close { return Theme.amber }
        return Theme.text.opacity(0.45)
    }

    var listHead: String {
        let count = transactions.count
        return count > 5 ? "5 LATEST OF \(count)" : "\(count) LATEST"
    }

    var spendLimitText: String {
        "\(formatDollars(spend)) / \(hasLimit ? formatDollars(limit) : "—")"
    }
}

private enum BudgetGridRow: Identifiable {
    case pair(BudgetTile, BudgetTile?)
    case expanded(BudgetTile)

    var id: String {
        switch self {
        case let .pair(left, right):
            "pair-\(left.id)-\(right?.id ?? "solo")"
        case let .expanded(tile):
            "expanded-\(tile.id)"
        }
    }
}

private struct SpectrumSegment: Identifiable {
    var id: String
    var label: String
    var limit: Double
    var ratio: Double
    var color: Color

    var abbr: String { String(label.prefix(3)).uppercased() }
}

private struct BudgetSpectrumBar: View {
    var segments: [SpectrumSegment]
    var expandedId: String?
    var onSelect: (String) -> Void

    var body: some View {
        let total = segments.reduce(0) { $0 + $1.limit }
        VStack(alignment: .leading, spacing: 6) {
            if segments.isEmpty || total <= 0 {
                Rectangle()
                    .fill(Theme.fillTrack)
                    .frame(height: 30)
            } else {
                GeometryReader { geo in
                    let gap = CGFloat(max(segments.count - 1, 0)) * 2
                    let usable = max(0, geo.size.width - gap)
                    HStack(spacing: 2) {
                        ForEach(segments) { segment in
                            let width = usable * CGFloat(segment.limit / total)
                            Button {
                                onSelect(segment.id)
                            } label: {
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Theme.fillTrack)
                                    Rectangle()
                                        .fill(segment.color)
                                        .frame(width: max(0, width * min(1, segment.ratio)))
                                }
                                .frame(width: width, height: 30)
                                .overlay {
                                    if expandedId == segment.id {
                                        Rectangle().strokeBorder(Theme.lime, lineWidth: 1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(segment.label)
                        }
                    }
                }
                .frame(height: 30)

                GeometryReader { geo in
                    let gap = CGFloat(max(segments.count - 1, 0)) * 2
                    let usable = max(0, geo.size.width - gap)
                    HStack(spacing: 2) {
                        ForEach(segments) { segment in
                            let share = segment.limit / total
                            let width = usable * CGFloat(share)
                            Text(share > 0.07 ? segment.abbr : "")
                                .font(.system(size: 8, design: .monospaced))
                                .tracking(0.4)
                                .foregroundStyle(expandedId == segment.id ? Theme.lime : Theme.faint)
                                .lineLimit(1)
                                .frame(width: width, alignment: .leading)
                        }
                    }
                }
                .frame(height: 12)
            }
        }
    }
}

private struct BudgetMeter: View {
    var ratio: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.fillTrack)
                Rectangle()
                    .fill(color)
                    .frame(width: geo.size.width * min(1, max(0, ratio)))
            }
        }
        .frame(height: 3)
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
            Rectangle()
                .fill(Theme.hairlineStrong)
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity)
            NightKicker(text: "Split transaction")
            Text(row.name)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.text)
            HStack {
                Text("TOTAL \(formatDollars(row.amount, cents: true))")
                Spacer()
                Text(abs(remaining) < 0.05 ? "BALANCED" : "LEFT \(formatDollars(remaining, cents: true))")
                    .foregroundStyle(canSave ? Theme.lime : Theme.coral)
            }
            .font(TypeScale.kicker)
            .foregroundStyle(Theme.dim)
            splitBar

            ForEach($lines) { $line in
                HStack(spacing: 2) {
                    Menu {
                        ForEach(options) { option in
                            Button(option.label) { line.category = option.id }
                        }
                    } label: {
                        Text("\(categoryLabel(line.category, custom: custom)) ▾")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.lime)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .background(Theme.text.opacity(0.06))
                    }
                    TextField("Amount", text: $line.amount)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .padding(12)
                        .frame(width: 96)
                        .background(Theme.fill)
                        .foregroundStyle(Theme.text)
                        .tint(Theme.lime)
                    if lines.count > 2 {
                        Button("×") {
                            lines.removeAll { $0.id == line.id }
                        }
                        .foregroundStyle(Theme.coral)
                    }
                }
            }

            HStack {
                Button("+ Add category") {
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
            .textCase(.uppercase)

            NightAction(label: "Save split", enabled: canSave) { onSave(parsed) }
            Button("Cancel", action: onCancel)
                .font(TypeScale.kicker)
                .textCase(.uppercase)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 24)
        .background(Theme.bg)
    }

    private var splitBar: some View {
        let colors: [Color] = [Theme.lime, Theme.text.opacity(0.55), Theme.amber, Theme.dim, Theme.ice]
        let weights = lines.map { max(0, Double($0.amount) ?? 0) }
        let remainder = max(0, remaining)
        let scale = max(row.amount, weights.reduce(0, +), 0.01)
        return GeometryReader { geo in
            let visible = weights.enumerated().filter { $0.element > 0 }
            let gapCount = max(visible.count + (remainder > 0.05 ? 1 : 0) - 1, 0)
            let usable = max(0, geo.size.width - CGFloat(gapCount) * 2)
            HStack(spacing: 2) {
                ForEach(Array(visible), id: \.offset) { item in
                    Rectangle()
                        .fill(colors[item.offset % colors.count])
                        .frame(width: usable * item.element / scale)
                }
                if remainder > 0.05 {
                    Rectangle()
                        .fill(Theme.fillTrack)
                        .frame(width: usable * remainder / scale)
                }
            }
        }
        .frame(height: 6)
    }
}
