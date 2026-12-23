import XCTest
@testable import ReturnsTracker

final class ItemKeyNormalizerTests: XCTestCase {
    func testPartNumberNormalizationIgnoresCaseAndWhitespace() {
        let firstKey = ItemKeyNormalizer.makeKey(partNumber: " bp-4421 ", itemName: "Brake Pads")
        let secondKey = ItemKeyNormalizer.makeKey(partNumber: "BP-4421", itemName: "Different Name")

        XCTAssertEqual(firstKey, "PN:BP-4421")
        XCTAssertEqual(firstKey, secondKey)
    }

    func testNameOnlyNormalizationCollapsesWhitespaceAndLowercases() {
        let key = ItemKeyNormalizer.makeKey(partNumber: "   ", itemName: "  Oil   Filter ")
        XCTAssertEqual(key, "NAME:oil filter")
    }

    func testEmptyPartNumberAndNameReturnsNil() {
        let key = ItemKeyNormalizer.makeKey(partNumber: " ", itemName: "\n\t")
        XCTAssertNil(key)
    }

    func testRankSuggestionsPrioritizesPrefixBeforeSubstringAndLimitsToFive() {
        let pnPrefixHigh = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "BRK-100",
            itemName: "Ceramic Pads",
            entryCount: 5
        )
        let pnPrefixLow = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "BRK-200",
            itemName: "Rotor Kit",
            entryCount: 2
        )
        let namePrefix = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "PAD-900",
            itemName: "Brk Line Hose",
            entryCount: 10
        )
        let pnSubstring = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "X-BRK-50",
            itemName: "Caliper Bolt",
            entryCount: 8
        )
        let nameSubstringHigh = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "KIT-01",
            itemName: "Front Brk Sensor",
            entryCount: 6
        )
        let nameSubstringLow = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "KIT-02",
            itemName: "Rear Brk Sensor",
            entryCount: 1
        )
        let zeroEntryCandidate = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "BRK-000",
            itemName: "Brk Unused",
            entryCount: 0
        )
        let nonMatching = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "OIL-10",
            itemName: "Oil Filter",
            entryCount: 20
        )

        let candidates = [
            nonMatching,
            nameSubstringLow,
            zeroEntryCandidate,
            nameSubstringHigh,
            pnSubstring,
            namePrefix,
            pnPrefixLow,
            pnPrefixHigh,
        ]

        let results = ItemKeyNormalizer.rankSuggestions(query: "  brk ", candidates: candidates)

        XCTAssertEqual(results.count, 5)
        XCTAssertEqual(
            results,
            [pnPrefixHigh, pnPrefixLow, namePrefix, pnSubstring, nameSubstringHigh]
        )
        XCTAssertFalse(results.contains(zeroEntryCandidate))
        XCTAssertFalse(results.contains(nameSubstringLow))
        XCTAssertEqual(
            ItemKeyNormalizer.rankSuggestions(query: " \n\t ", candidates: candidates),
            []
        )
    }

    func testSmartDefaultConditionsMatchSpec() {
        XCTAssertEqual(ReturnCategory.keptInStore.defaultCondition, .new)
        XCTAssertEqual(ReturnCategory.distributionCenter.defaultCondition, .new)
        XCTAssertEqual(ReturnCategory.warranty.defaultCondition, .usedOrDefective)
        XCTAssertEqual(ReturnCategory.core.defaultCondition, .usedOrDefective)
    }

    func testHistoryConditionFilterMatchesExpectedConditions() {
        XCTAssertTrue(HistoryConditionFilter.all.matches(.new))
        XCTAssertTrue(HistoryConditionFilter.all.matches(.usedOrDefective))
        XCTAssertTrue(HistoryConditionFilter.new.matches(.new))
        XCTAssertFalse(HistoryConditionFilter.new.matches(.usedOrDefective))
        XCTAssertFalse(HistoryConditionFilter.usedOrDefective.matches(.new))
        XCTAssertTrue(HistoryConditionFilter.usedOrDefective.matches(.usedOrDefective))
    }

    func testInsightsFiltersAndTimeframesMatchSpec() {
        XCTAssertEqual(InsightsTimeframe.sevenDays.rawValue, "7D")
        XCTAssertEqual(InsightsTimeframe.sevenDays.dayCount, 7)
        XCTAssertEqual(InsightsTimeframe.thirtyDays.rawValue, "30D")
        XCTAssertEqual(InsightsTimeframe.thirtyDays.dayCount, 30)
        XCTAssertEqual(InsightsTimeframe.ninetyDays.rawValue, "90D")
        XCTAssertEqual(InsightsTimeframe.ninetyDays.dayCount, 90)
        XCTAssertEqual(InsightsTimeframe.allTime.rawValue, "All")
        XCTAssertNil(InsightsTimeframe.allTime.dayCount)

        XCTAssertTrue(InsightsFocusFilter.all.matches(category: .core, condition: .usedOrDefective))
        XCTAssertTrue(InsightsFocusFilter.returnedAsNew.matches(category: .warranty, condition: .new))
        XCTAssertFalse(InsightsFocusFilter.returnedAsNew.matches(category: .keptInStore, condition: .usedOrDefective))
        XCTAssertTrue(InsightsFocusFilter.warranties.matches(category: .warranty, condition: .usedOrDefective))
        XCTAssertTrue(InsightsFocusFilter.distributionCenter.matches(category: .distributionCenter, condition: .new))
        XCTAssertTrue(InsightsFocusFilter.keptInStore.matches(category: .keptInStore, condition: .new))
        XCTAssertTrue(InsightsFocusFilter.cores.matches(category: .core, condition: .usedOrDefective))
    }

    func testReturnItemLabelsAndEntryRawValueBacking() {
        let both = ReturnItem(partNumber: " BP-4421 ", itemName: " Brake Pads ", normalizedKey: "PN:BP-4421")
        XCTAssertEqual(both.primaryLabel, "Brake Pads")
        XCTAssertEqual(both.secondaryLabel, "BP-4421")
        XCTAssertEqual(both.compactLabel, "BP-4421 · Brake Pads")

        let partOnly = ReturnItem(partNumber: "BP-4421", itemName: "", normalizedKey: "PN:BP-4421")
        XCTAssertEqual(partOnly.primaryLabel, "BP-4421")
        XCTAssertNil(partOnly.secondaryLabel)
        XCTAssertEqual(partOnly.compactLabel, "BP-4421")

        let nameOnly = ReturnItem(partNumber: "", itemName: "Oil Filter", normalizedKey: "NAME:oil filter")
        XCTAssertEqual(nameOnly.primaryLabel, "Oil Filter")
        XCTAssertNil(nameOnly.secondaryLabel)
        XCTAssertEqual(nameOnly.compactLabel, "Oil Filter")

        let entry = ReturnEntry(quantity: 2, category: .warranty)
        XCTAssertEqual(entry.categoryRawValue, ReturnCategory.warranty.rawValue)
        XCTAssertEqual(entry.conditionRawValue, ReturnCondition.usedOrDefective.rawValue)
        XCTAssertEqual(entry.category, .warranty)
        XCTAssertEqual(entry.condition, .usedOrDefective)

        entry.category = .keptInStore
        entry.condition = .new
        XCTAssertEqual(entry.categoryRawValue, ReturnCategory.keptInStore.rawValue)
        XCTAssertEqual(entry.conditionRawValue, ReturnCondition.new.rawValue)
    }
}
