import Foundation

var failures: [String] = []

func fail(_ message: String) {
    failures.append(message)
}

func event(
    _ name: String,
    id: String = "tx",
    plaid: String? = nil,
    stored: String? = nil,
    plaidBacked: Bool = true,
    date: String = "2026-10-01"
) -> MoneyEvent {
    MoneyEvent(
        id: id,
        date: date,
        name: name,
        merchant: name,
        amount: 12,
        isIncome: false,
        storedCategory: stored,
        isPlaid: plaidBacked,
        plaidCategory: plaid
    )
}

func testRecommendFromMerchant() {
    let resolution = CategoryEngine.explain(event: event("Starbucks"), overrides: [], rules: [])
    if resolution.category != SpendCategory.food.rawValue || resolution.decision != .recommended {
        fail("starbucks should be a food recommendation, got \(resolution)")
    }
}

func testPlaidCategoryRecommends() {
    let resolution = CategoryEngine.explain(
        event: event("ACME", plaid: "FOOD_AND_DRINK"),
        overrides: [],
        rules: []
    )
    if resolution.category != SpendCategory.food.rawValue || resolution.decision != .recommended {
        fail("plaid food should recommend food, got \(resolution)")
    }
}

func testRulesBeatAutoDetect() {
    let rules = [CategoryRule(id: "rule", pattern: "Netflix", category: SpendCategory.shopping.rawValue)]
    let resolution = CategoryEngine.explain(
        event: event("Netflix", plaid: "ENTERTAINMENT"),
        overrides: [],
        rules: rules
    )
    if resolution.category != SpendCategory.shopping.rawValue || resolution.decision != .rule {
        fail("saved rule should beat auto-detect, got \(resolution)")
    }
}

func testManualBeatsRule() {
    let rules = [CategoryRule(id: "rule", pattern: "Netflix", category: SpendCategory.shopping.rawValue)]
    let overrides = [TransactionCategoryOverride(id: "tx", category: SpendCategory.entertainment.rawValue, manual: true)]
    let resolution = CategoryEngine.explain(
        event: event("Netflix", plaid: "ENTERTAINMENT"),
        overrides: overrides,
        rules: rules
    )
    if resolution.category != SpendCategory.entertainment.rawValue || resolution.decision != .manual {
        fail("approved override should stick, got \(resolution)")
    }
}

func testPriorApprovalSuggestsWithoutFiling() {
    let prior = event("Northwind Supply", id: "old", date: "2026-09-02")
    let current = event("Northwind Supply", id: "new", date: "2026-10-01")
    let overrides = [TransactionCategoryOverride(id: "old", category: SpendCategory.shopping.rawValue, manual: true)]
    let resolution = CategoryEngine.explain(
        event: current,
        overrides: overrides,
        rules: [],
        history: [prior, current]
    )
    if resolution.category != SpendCategory.uncategorized.rawValue || resolution.decision != .uncategorized {
        fail("prior approval should keep the charge uncategorized, got \(resolution)")
    }
    if resolution.suggestion != SpendCategory.shopping.rawValue {
        fail("prior approval should suggest shopping, got \(resolution)")
    }
    let approved = TransactionCategoryOverride(id: "new", category: SpendCategory.shopping.rawValue, manual: true)
    let after = CategoryEngine.explain(
        event: current,
        overrides: overrides + [approved],
        rules: [],
        history: [prior, current]
    )
    if after.category != SpendCategory.shopping.rawValue || after.decision != .manual {
        fail("approve should file shopping, got \(after)")
    }
}

func testUnknownPlaidStaysUncategorized() {
    let resolution = CategoryEngine.explain(
        event: event("Widget Co", plaid: "UNKNOWN_WIDGET"),
        overrides: [],
        rules: []
    )
    if resolution.category != SpendCategory.uncategorized.rawValue || resolution.decision != .uncategorized {
        fail("unknown plaid category should stay uncategorized, got \(resolution)")
    }
    if resolution.suggestion != nil {
        fail("unknown plaid category should not suggest a category, got \(resolution)")
    }
}

func testStoredManualEntryStays() {
    let resolution = CategoryEngine.explain(
        event: event("Corner store", stored: SpendCategory.shopping.rawValue, plaidBacked: false),
        overrides: [],
        rules: []
    )
    if resolution.category != SpendCategory.shopping.rawValue || resolution.decision != .stored {
        fail("typed category should stay, got \(resolution)")
    }
}

@main
struct CategoryCheckMain {
    static func main() {
        testRecommendFromMerchant()
        testPlaidCategoryRecommends()
        testRulesBeatAutoDetect()
        testManualBeatsRule()
        testPriorApprovalSuggestsWithoutFiling()
        testUnknownPlaidStaysUncategorized()
        testStoredManualEntryStays()
        if failures.isEmpty {
            print("category checks passed")
        } else {
            print("\(failures.count) category check(s) failed")
            for failure in failures {
                print("---")
                print(failure)
            }
            exit(1)
        }
    }
}
