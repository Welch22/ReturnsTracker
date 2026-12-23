import XCTest
@testable import ReturnsTracker

final class LogFormDraftTests: XCTestCase {
    func testSelectCategoryAppliesSmartDefaultWhenNotOverridden() {
        var draft = LogFormDraft(category: .keptInStore)

        XCTAssertEqual(draft.category, .keptInStore)
        XCTAssertEqual(draft.condition, .new)
        XCTAssertFalse(draft.didManuallyOverrideCondition)

        draft.selectCategory(.warranty)
        XCTAssertEqual(draft.category, .warranty)
        XCTAssertEqual(draft.condition, .usedOrDefective)
        XCTAssertFalse(draft.didManuallyOverrideCondition)

        draft.selectCategory(.distributionCenter)
        XCTAssertEqual(draft.category, .distributionCenter)
        XCTAssertEqual(draft.condition, .new)
        XCTAssertFalse(draft.didManuallyOverrideCondition)

        draft.selectCategory(.core)
        XCTAssertEqual(draft.category, .core)
        XCTAssertEqual(draft.condition, .usedOrDefective)
        XCTAssertFalse(draft.didManuallyOverrideCondition)
    }

    func testManualConditionOverridePersistsAcrossCategorySwitches() {
        var draft = LogFormDraft(category: .keptInStore)

        draft.selectCondition(.new)
        XCTAssertTrue(draft.didManuallyOverrideCondition)
        XCTAssertEqual(draft.condition, .new)

        draft.selectCategory(.warranty)
        XCTAssertEqual(draft.category, .warranty)
        XCTAssertEqual(draft.condition, .new)
        XCTAssertTrue(draft.didManuallyOverrideCondition)

        draft.selectCategory(.core)
        XCTAssertEqual(draft.category, .core)
        XCTAssertEqual(draft.condition, .new)

        draft.selectCondition(.usedOrDefective)
        draft.selectCategory(.distributionCenter)
        XCTAssertEqual(draft.category, .distributionCenter)
        XCTAssertEqual(draft.condition, .usedOrDefective)
        XCTAssertTrue(draft.didManuallyOverrideCondition)
    }

    func testResetClearsManualOverrideAndRestoresDefaults() {
        let candidate = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "BP-4421",
            itemName: "Ceramic Brake Pads",
            entryCount: 4
        )
        var draft = LogFormDraft(category: .warranty)
        draft.applySuggestion(candidate)
        draft.setQuantity(3)
        draft.selectCondition(.new)
        draft.notes = "Customer opened box"
        draft.returnedAt = Date(timeIntervalSince1970: 1_700_000_000)

        let beforeReset = Date()
        draft.reset()

        XCTAssertEqual(draft.partNumber, "")
        XCTAssertEqual(draft.itemName, "")
        XCTAssertNil(draft.selectedItemID)
        XCTAssertEqual(draft.quantity, 1)
        XCTAssertEqual(draft.notes, "")
        XCTAssertFalse(draft.didManuallyOverrideCondition)
        XCTAssertEqual(draft.category, .warranty)
        XCTAssertEqual(draft.condition, draft.category.defaultCondition)
        XCTAssertGreaterThanOrEqual(draft.returnedAt.timeIntervalSince1970, beforeReset.timeIntervalSince1970 - 1)
        XCTAssertFalse(draft.canSubmit)

        // Smart default should resume working after reset.
        draft.selectCategory(.keptInStore)
        XCTAssertEqual(draft.condition, .new)
    }

    func testApplySuggestionPopulatesFieldsAndBindsSelectedItemID() {
        let candidateID = UUID()
        let candidate = ItemSuggestionCandidate(
            id: candidateID,
            partNumber: "ALT-902",
            itemName: "Alternator",
            entryCount: 6
        )
        var draft = LogFormDraft()

        draft.applySuggestion(candidate)

        XCTAssertEqual(draft.partNumber, "ALT-902")
        XCTAssertEqual(draft.itemName, "Alternator")
        XCTAssertEqual(draft.selectedItemID, candidateID)
        XCTAssertTrue(draft.canSubmit)
    }

    func testEditingPartNumberToDifferentValueClearsSelectedItemID() {
        let candidateID = UUID()
        let candidate = ItemSuggestionCandidate(
            id: candidateID,
            partNumber: "BP-4421",
            itemName: "Ceramic Brake Pads",
            entryCount: 5
        )
        var draft = LogFormDraft()
        draft.applySuggestion(candidate)

        // Casing/whitespace-only change keeps the same normalized part number and preserves binding.
        draft.partNumber = " bp-4421 "
        XCTAssertEqual(draft.selectedItemID, candidateID)

        // Changing to a different normalized part number clears selectedItemID.
        draft.partNumber = "BP-9999"
        XCTAssertNil(draft.selectedItemID)

        // Re-apply and clear part number entirely -> also clears selectedItemID.
        draft.applySuggestion(candidate)
        XCTAssertEqual(draft.selectedItemID, candidateID)
        draft.partNumber = "   "
        XCTAssertNil(draft.selectedItemID)
    }

    func testClearingBothFieldsAndNameOnlySuggestionBehavior() {
        let partCandidate = ItemSuggestionCandidate(
            id: UUID(),
            partNumber: "FLT-108",
            itemName: "Oil Filter",
            entryCount: 3
        )
        var draft = LogFormDraft()
        draft.applySuggestion(partCandidate)

        draft.partNumber = ""
        draft.itemName = ""
        XCTAssertNil(draft.selectedItemID)
        XCTAssertFalse(draft.canSubmit)

        let nameOnlyID = UUID()
        let nameOnlyCandidate = ItemSuggestionCandidate(
            id: nameOnlyID,
            partNumber: "",
            itemName: "Oil Filter",
            entryCount: 2
        )
        draft.applySuggestion(nameOnlyCandidate)
        XCTAssertEqual(draft.selectedItemID, nameOnlyID)

        // Adding a part number to a name-only suggestion preserves selectedItemID for enrichment.
        draft.partNumber = "FLT-108"
        XCTAssertEqual(draft.selectedItemID, nameOnlyID)

        // Changing the item name to a different product clears selectedItemID.
        draft.itemName = "Air Filter"
        XCTAssertNil(draft.selectedItemID)
    }

    func testClearingItemNameAfterNameOnlySuggestionUnbindsSelectedItemID() {
        let nameOnlyID = UUID()
        let nameOnlyCandidate = ItemSuggestionCandidate(
            id: nameOnlyID,
            partNumber: "",
            itemName: "Oil Filter",
            entryCount: 3
        )
        var draft = LogFormDraft()
        draft.applySuggestion(nameOnlyCandidate)
        XCTAssertEqual(draft.selectedItemID, nameOnlyID)

        // Adding a part number while keeping the same name preserves binding for enrichment.
        draft.partNumber = "FLT-108"
        XCTAssertEqual(draft.selectedItemID, nameOnlyID)

        // Clearing itemName must unbind selectedItemID so the existing name-only item is not corrupted.
        draft.itemName = ""
        XCTAssertNil(draft.selectedItemID)
        XCTAssertTrue(draft.canSubmit)

        // Whitespace-only itemName after adding a part number also unbinds selectedItemID.
        draft.applySuggestion(nameOnlyCandidate)
        draft.partNumber = "FLT-200"
        XCTAssertEqual(draft.selectedItemID, nameOnlyID)
        draft.itemName = "   "
        XCTAssertNil(draft.selectedItemID)
    }

    func testCanSubmitValidationAndQuantityClamping() {
        var draft = LogFormDraft()
        XCTAssertFalse(draft.canSubmit)

        draft.partNumber = "  \t "
        draft.itemName = " \n "
        XCTAssertFalse(draft.canSubmit)

        draft.partNumber = "BP-4421"
        XCTAssertTrue(draft.canSubmit)

        draft.quantity = 0
        XCTAssertFalse(draft.canSubmit)

        draft.setQuantity(-5)
        XCTAssertEqual(draft.quantity, 1)
        XCTAssertTrue(draft.canSubmit)

        draft.decrementQuantity()
        XCTAssertEqual(draft.quantity, 1)

        draft.incrementQuantity()
        XCTAssertEqual(draft.quantity, 2)

        draft.decrementQuantity()
        XCTAssertEqual(draft.quantity, 1)

        draft.partNumber = ""
        draft.itemName = "Brake Fluid"
        XCTAssertTrue(draft.canSubmit)
    }

    func testToastLabelPrefersNormalizedPartNumberOverItemName() {
        var draft = LogFormDraft(partNumber: " bp-4421 ", itemName: "Ceramic Brake Pads")
        XCTAssertEqual(draft.toastLabel, "BP-4421")

        draft.partNumber = ""
        XCTAssertEqual(draft.toastLabel, "Ceramic Brake Pads")

        draft.itemName = "   "
        XCTAssertEqual(draft.toastLabel, "Item")
    }
}
