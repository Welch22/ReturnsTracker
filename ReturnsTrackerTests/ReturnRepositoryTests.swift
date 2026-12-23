import Foundation
import SwiftData
import XCTest
@testable import ReturnsTracker

@MainActor
final class ReturnRepositoryTests: XCTestCase {
    private func makeInMemoryContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(
            for: ReturnItem.self, ReturnEntry.self,
            configurations: configuration
        )
    }

    private func fetchItems(in context: ModelContext) throws -> [ReturnItem] {
        try context.fetch(FetchDescriptor<ReturnItem>())
    }

    private func fetchEntries(in context: ModelContext) throws -> [ReturnEntry] {
        try context.fetch(FetchDescriptor<ReturnEntry>())
    }

    func testLogReturnReusesCanonicalItemAcrossCasingAndWhitespace() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
        let secondDate = Date(timeIntervalSince1970: 1_700_003_600)

        let firstEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "bp-4421",
            itemName: "",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: firstDate,
            notes: "First return"
        )

        let secondEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: " BP-4421 ",
            itemName: "",
            selectedItem: nil,
            quantity: 2,
            category: .keptInStore,
            condition: .new,
            returnedAt: secondDate,
            notes: "Second return"
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(items.first?.normalizedKey, "PN:BP-4421")
        XCTAssertEqual(items.first?.partNumber, "BP-4421")
        XCTAssertEqual(firstEntry.item?.id, items.first?.id)
        XCTAssertEqual(secondEntry.item?.id, items.first?.id)
        XCTAssertEqual(items.first?.entries.count, 2)
    }

    func testLogReturnViaSelectedItemEnrichesMissingField() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let firstEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: ""
        )

        let selectedItem = try XCTUnwrap(firstEntry.item)
        XCTAssertEqual(selectedItem.itemName, "")

        let secondEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "Brake Pads",
            selectedItem: selectedItem,
            quantity: 2,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: Date(timeIntervalSince1970: 1_700_010_000),
            notes: "Defective pad"
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(selectedItem.itemName, "Brake Pads")
        XCTAssertEqual(selectedItem.partNumber, "BP-4421")
        XCTAssertEqual(secondEntry.item?.id, selectedItem.id)
    }

    func testLogReturnViaSelectedItemCollidingPartNumberAttachesToCanonicalItem() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let nameOnlyEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "",
            itemName: "Oil Filter",
            selectedItem: nil,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: ""
        )
        let partOnlyEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "FLT-108",
            itemName: "",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_001_000),
            notes: ""
        )

        let nameOnlyItem = try XCTUnwrap(nameOnlyEntry.item)
        let canonicalPartItem = try XCTUnwrap(partOnlyEntry.item)

        let thirdEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "flt-108",
            itemName: "Oil Filter",
            selectedItem: nameOnlyItem,
            quantity: 1,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: Date(timeIntervalSince1970: 1_700_002_000),
            notes: ""
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(thirdEntry.item?.id, canonicalPartItem.id)
        XCTAssertEqual(canonicalPartItem.itemName, "Oil Filter")
        XCTAssertEqual(canonicalPartItem.entries.count, 2)
        XCTAssertEqual(nameOnlyItem.entries.count, 1)
    }

    func testDeleteLastEntryPrunesOrphanItem() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let entry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "ORPHAN-1",
            itemName: "Temp Item",
            selectedItem: nil,
            quantity: 1,
            category: .core,
            condition: .usedOrDefective,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: ""
        )

        XCTAssertEqual(try fetchItems(in: context).count, 1)
        XCTAssertEqual(try fetchEntries(in: context).count, 1)

        try ReturnRepository.deleteEntry(entry, in: context)

        XCTAssertEqual(try fetchEntries(in: context).count, 0)
        XCTAssertEqual(try fetchItems(in: context).count, 0)
    }

    func testDeleteOneOfMultipleEntriesPreservesParentItem() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let firstEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "KEEP-1",
            itemName: "Spark Plug",
            selectedItem: nil,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: ""
        )
        let secondEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "KEEP-1",
            itemName: "Spark Plug",
            selectedItem: nil,
            quantity: 4,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: Date(timeIntervalSince1970: 1_700_005_000),
            notes: ""
        )

        try ReturnRepository.deleteEntry(firstEntry, in: context)

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.id, secondEntry.id)
        XCTAssertEqual(items.first?.entries.count, 1)
    }

    func testUpdateEntryRelinksAndPrunesOldOrphan() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let updatedDate = Date(timeIntervalSince1970: 1_700_050_000)

        let entry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "OLD-1",
            itemName: "Old Part",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: "Initial"
        )

        try ReturnRepository.updateEntry(
            entry,
            in: context,
            partNumber: "NEW-2",
            itemName: "New Part",
            quantity: 3,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: updatedDate,
            notes: "  Relinked note  "
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(items.first?.normalizedKey, "PN:NEW-2")
        XCTAssertEqual(items.first?.partNumber, "NEW-2")
        XCTAssertEqual(items.first?.itemName, "New Part")
        XCTAssertEqual(entry.item?.id, items.first?.id)
        XCTAssertEqual(entry.quantity, 3)
        XCTAssertEqual(entry.category, .warranty)
        XCTAssertEqual(entry.condition, .usedOrDefective)
        XCTAssertEqual(entry.returnedAt, updatedDate)
        XCTAssertEqual(entry.notes, "Relinked note")
    }

    func testUpdateOrMergeItemCombinesEntriesOnKeyCollision() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let oilEntry1 = try ReturnRepository.logReturn(
            in: context,
            partNumber: "",
            itemName: "Oil Filter",
            selectedItem: nil,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: "Entry 1"
        )
        let oilEntry2 = try ReturnRepository.logReturn(
            in: context,
            partNumber: "",
            itemName: "Oil Filter",
            selectedItem: nil,
            quantity: 2,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: Date(timeIntervalSince1970: 1_700_001_000),
            notes: "Entry 2"
        )
        let partEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "FLT-108",
            itemName: "",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_002_000),
            notes: "Entry 3"
        )

        let oilFilterItem = try XCTUnwrap(oilEntry1.item)
        let partItem = try XCTUnwrap(partEntry.item)
        XCTAssertEqual(oilEntry2.item?.id, oilFilterItem.id)
        XCTAssertEqual(try fetchItems(in: context).count, 2)

        let collision = try ReturnRepository.checkItemUpdateCollision(
            for: oilFilterItem,
            newPartNumber: "flt-108",
            newItemName: "Oil Filter",
            in: context
        )
        XCTAssertEqual(collision, .willMerge(into: partItem))

        let mergedItem = try ReturnRepository.updateOrMergeItem(
            oilFilterItem,
            newPartNumber: "flt-108",
            newItemName: "Oil Filter",
            in: context
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(mergedItem.id, partItem.id)
        XCTAssertEqual(mergedItem.partNumber, "FLT-108")
        XCTAssertEqual(mergedItem.itemName, "Oil Filter")
        XCTAssertEqual(mergedItem.normalizedKey, "PN:FLT-108")
        XCTAssertEqual(mergedItem.entries.count, 3)
        XCTAssertTrue(entries.allSatisfy { $0.item?.id == mergedItem.id })
    }

    func testCheckItemUpdateCollisionReturnsNoneAndUpdatesInPlaceWithoutCollision() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let entry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "",
            itemName: "Air Filter",
            selectedItem: nil,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: ""
        )
        let item = try XCTUnwrap(entry.item)

        let collision = try ReturnRepository.checkItemUpdateCollision(
            for: item,
            newPartNumber: "af-900",
            newItemName: "Cabin Air Filter",
            in: context
        )
        XCTAssertEqual(collision, .none)

        let updated = try ReturnRepository.updateOrMergeItem(
            item,
            newPartNumber: "af-900",
            newItemName: "Cabin Air Filter",
            in: context
        )

        XCTAssertEqual(updated.id, item.id)
        XCTAssertEqual(updated.partNumber, "AF-900")
        XCTAssertEqual(updated.itemName, "Cabin Air Filter")
        XCTAssertEqual(updated.normalizedKey, "PN:AF-900")
        XCTAssertEqual(try fetchItems(in: context).count, 1)
        XCTAssertEqual(try fetchEntries(in: context).count, 1)
    }

    func testPruneOrphanItemsRemovesOnlyEmptyItems() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let orphan = ReturnItem(
            partNumber: "EMPTY-1",
            itemName: "Empty Item",
            normalizedKey: "PN:EMPTY-1"
        )
        context.insert(orphan)
        try context.save()

        _ = try ReturnRepository.logReturn(
            in: context,
            partNumber: "ACTIVE-1",
            itemName: "Active Item",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: ""
        )

        XCTAssertEqual(try fetchItems(in: context).count, 2)

        try ReturnRepository.pruneOrphanItems(in: context)

        let remainingItems = try fetchItems(in: context)
        XCTAssertEqual(remainingItems.count, 1)
        XCTAssertEqual(remainingItems.first?.normalizedKey, "PN:ACTIVE-1")
    }

    func testLogReturnRejectsEmptyIdentifierAndZeroQuantity() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        XCTAssertThrowsError(
            try ReturnRepository.logReturn(
                in: context,
                partNumber: "   ",
                itemName: "\n\t",
                selectedItem: nil,
                quantity: 1,
                category: .distributionCenter,
                condition: .new,
                returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
                notes: ""
            )
        ) { error in
            XCTAssertEqual(error as? ReturnRepositoryError, .emptyIdentifier)
        }

        XCTAssertThrowsError(
            try ReturnRepository.logReturn(
                in: context,
                partNumber: "BP-4421",
                itemName: "Brake Pads",
                selectedItem: nil,
                quantity: 0,
                category: .distributionCenter,
                condition: .new,
                returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
                notes: ""
            )
        ) { error in
            XCTAssertEqual(error as? ReturnRepositoryError, .invalidQuantity)
        }

        XCTAssertEqual(try fetchItems(in: context).count, 0)
        XCTAssertEqual(try fetchEntries(in: context).count, 0)
    }

    func testUpdateOrMergeItemThrowsItemNotFoundForUnpersistedItem() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let detachedItem = ReturnItem(
            partNumber: "GHOST-1",
            itemName: "Detached",
            normalizedKey: "PN:GHOST-1"
        )

        XCTAssertThrowsError(
            try ReturnRepository.updateOrMergeItem(
                detachedItem,
                newPartNumber: "GHOST-2",
                newItemName: "Detached",
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? ReturnRepositoryError, .itemNotFound)
        }
    }

    func testLogReturnWithDetachedSelectedItemFallsThroughWithoutOrphanOrOverwrite() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let existingEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "Original Brake Pads",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_000_000),
            notes: "Initial"
        )
        let persistedItem = try XCTUnwrap(existingEntry.item)

        // Case 1: Detached selectedItem with a different normalizedKey must NOT be inserted as an orphan.
        let detachedOtherItem = ReturnItem(
            partNumber: "DETACHED-99",
            itemName: "Detached Other",
            normalizedKey: "PN:DETACHED-99"
        )
        let secondEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "Original Brake Pads",
            selectedItem: detachedOtherItem,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: Date(timeIntervalSince1970: 1_700_001_000),
            notes: "With unrelated detached item"
        )

        // Case 2: Detached selectedItem with the same normalizedKey must NOT overwrite the persisted item.
        let detachedSameKeyItem = ReturnItem(
            partNumber: "BP-4421",
            itemName: "Corrupted Detached Name",
            normalizedKey: "PN:BP-4421"
        )
        let thirdEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "Corrupted Detached Name",
            selectedItem: detachedSameKeyItem,
            quantity: 2,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: Date(timeIntervalSince1970: 1_700_002_000),
            notes: "With colliding detached item"
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(items.first?.id, persistedItem.id)
        XCTAssertEqual(items.first?.itemName, "Original Brake Pads")
        XCTAssertEqual(secondEntry.item?.id, persistedItem.id)
        XCTAssertEqual(thirdEntry.item?.id, persistedItem.id)
        XCTAssertNil(detachedOtherItem.modelContext)
        XCTAssertNil(detachedSameKeyItem.modelContext)
    }

    func testUpdateEntryInPlaceFixesItemNameTypoAndCasing() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. Part-numbered item: fix typo in itemName in place.
        let partEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "Brak Pads",
            selectedItem: nil,
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )
        let partItem = try XCTUnwrap(partEntry.item)

        try ReturnRepository.updateEntry(
            partEntry,
            in: context,
            partNumber: "bp-4421",
            itemName: "Brake Pads",
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )

        XCTAssertEqual(partEntry.item?.id, partItem.id)
        XCTAssertEqual(partItem.partNumber, "BP-4421")
        XCTAssertEqual(partItem.itemName, "Brake Pads")
        XCTAssertEqual(partItem.normalizedKey, "PN:BP-4421")

        // 2. Single-entry part-numbered item: clearing itemName clears it in place.
        try ReturnRepository.updateEntry(
            partEntry,
            in: context,
            partNumber: "BP-4421",
            itemName: "",
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )
        XCTAssertEqual(partItem.itemName, "")

        // Restore name and add a second entry; clearing itemName on multi-entry item preserves shared name.
        try ReturnRepository.updateEntry(
            partEntry,
            in: context,
            partNumber: "BP-4421",
            itemName: "Brake Pads",
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )
        _ = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-4421",
            itemName: "Brake Pads",
            selectedItem: nil,
            quantity: 2,
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: baseDate.addingTimeInterval(60),
            notes: ""
        )
        try ReturnRepository.updateEntry(
            partEntry,
            in: context,
            partNumber: "BP-4421",
            itemName: "",
            quantity: 1,
            category: .distributionCenter,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )
        XCTAssertEqual(partItem.itemName, "Brake Pads")

        // 3. Name-only item: update capitalization in place.
        let nameEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "",
            itemName: "oil filter",
            selectedItem: nil,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )
        let nameItem = try XCTUnwrap(nameEntry.item)

        try ReturnRepository.updateEntry(
            nameEntry,
            in: context,
            partNumber: "",
            itemName: "Oil Filter",
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )

        XCTAssertEqual(nameEntry.item?.id, nameItem.id)
        XCTAssertEqual(nameItem.itemName, "Oil Filter")
        XCTAssertEqual(nameItem.normalizedKey, "NAME:oil filter")
        XCTAssertEqual(try fetchItems(in: context).count, 2)
    }

    func testLogReturnWithNameOnlySelectedItemAndClearedNameDoesNotCorruptExistingItem() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        let firstEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "",
            itemName: "Oil Filter",
            selectedItem: nil,
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: baseDate,
            notes: ""
        )
        let nameOnlyItem = try XCTUnwrap(firstEntry.item)

        // Passing a different part number with an empty itemName must NOT mutate the name-only catalog item.
        let secondEntry = try ReturnRepository.logReturn(
            in: context,
            partNumber: "BP-9999",
            itemName: "",
            selectedItem: nameOnlyItem,
            quantity: 2,
            category: .distributionCenter,
            condition: .new,
            returnedAt: baseDate.addingTimeInterval(60),
            notes: ""
        )

        let items = try fetchItems(in: context)
        let entries = try fetchEntries(in: context)

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(nameOnlyItem.partNumber, "")
        XCTAssertEqual(nameOnlyItem.itemName, "Oil Filter")
        XCTAssertEqual(nameOnlyItem.normalizedKey, "NAME:oil filter")
        XCTAssertEqual(nameOnlyItem.entries.count, 1)

        let createdItem = try XCTUnwrap(secondEntry.item)
        XCTAssertNotEqual(createdItem.id, nameOnlyItem.id)
        XCTAssertEqual(createdItem.partNumber, "BP-9999")
        XCTAssertEqual(createdItem.itemName, "")
        XCTAssertEqual(createdItem.normalizedKey, "PN:BP-9999")
    }
}
