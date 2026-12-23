import Foundation
import SwiftData

enum ReturnRepositoryError: Error, Equatable, LocalizedError {
    case emptyIdentifier
    case invalidQuantity
    case itemNotFound

    var errorDescription: String? {
        switch self {
        case .emptyIdentifier:
            return "Enter a part number or item name."
        case .invalidQuantity:
            return "Quantity must be at least 1."
        case .itemNotFound:
            return "The selected item could not be found."
        }
    }
}

enum ItemUpdateCollision: Equatable {
    case none
    case willMerge(into: ReturnItem)

    static func == (lhs: ItemUpdateCollision, rhs: ItemUpdateCollision) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none):
            return true
        case (.willMerge(into: let lhsTarget), .willMerge(into: let rhsTarget)):
            return lhsTarget.id == rhsTarget.id
        default:
            return false
        }
    }
}

struct ReturnRepository {
    @discardableResult
    static func logReturn(
        in context: ModelContext,
        partNumber: String,
        itemName: String,
        selectedItem: ReturnItem? = nil,
        quantity: Int,
        category: ReturnCategory,
        condition: ReturnCondition,
        returnedAt: Date = .now,
        notes: String = ""
    ) throws -> ReturnEntry {
        guard quantity >= 1 else {
            throw ReturnRepositoryError.invalidQuantity
        }

        let cleanedPartNumber = ItemKeyNormalizer.normalizedPartNumber(partNumber)
        let cleanedItemName = ItemKeyNormalizer.cleanWhitespace(itemName)
        let cleanedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let targetKey = ItemKeyNormalizer.makeKey(
            partNumber: cleanedPartNumber,
            itemName: cleanedItemName
        ) else {
            throw ReturnRepositoryError.emptyIdentifier
        }

        let canonicalItem = try resolveItemForLog(
            selectedItem: selectedItem,
            cleanedPartNumber: cleanedPartNumber,
            cleanedItemName: cleanedItemName,
            targetKey: targetKey,
            in: context
        )

        let entry = ReturnEntry(
            item: nil,
            quantity: quantity,
            category: category,
            condition: condition,
            returnedAt: returnedAt,
            notes: cleanedNotes
        )
        context.insert(entry)
        entry.item = canonicalItem
        if !canonicalItem.entries.contains(where: { $0.id == entry.id }) {
            canonicalItem.entries.append(entry)
        }

        try context.save()
        return entry
    }

    static func updateEntry(
        _ entry: ReturnEntry,
        in context: ModelContext,
        partNumber: String,
        itemName: String,
        quantity: Int,
        category: ReturnCategory,
        condition: ReturnCondition,
        returnedAt: Date,
        notes: String
    ) throws {
        guard quantity >= 1 else {
            throw ReturnRepositoryError.invalidQuantity
        }

        let cleanedPartNumber = ItemKeyNormalizer.normalizedPartNumber(partNumber)
        let cleanedItemName = ItemKeyNormalizer.cleanWhitespace(itemName)
        let cleanedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let targetKey = ItemKeyNormalizer.makeKey(
            partNumber: cleanedPartNumber,
            itemName: cleanedItemName
        ) else {
            throw ReturnRepositoryError.emptyIdentifier
        }

        let entryID = entry.id
        let oldItem = entry.item

        let destinationItem: ReturnItem
        if let oldItem, oldItem.normalizedKey == targetKey {
            if !cleanedPartNumber.isEmpty {
                oldItem.partNumber = cleanedPartNumber
            }
            if !cleanedItemName.isEmpty {
                oldItem.itemName = cleanedItemName
            } else if !cleanedPartNumber.isEmpty {
                let activeEntryCount = oldItem.entries.filter {
                    !$0.isDeleted && $0.modelContext != nil
                }.count
                if activeEntryCount <= 1 {
                    oldItem.itemName = ""
                }
            }
            destinationItem = oldItem
        } else {
            destinationItem = try resolveOrCreateItem(
                cleanedPartNumber: cleanedPartNumber,
                cleanedItemName: cleanedItemName,
                targetKey: targetKey,
                in: context
            )

            if let oldItem {
                oldItem.entries.removeAll { $0.id == entryID }
            }
            entry.item = destinationItem
            if !destinationItem.entries.contains(where: { $0.id == entryID }) {
                destinationItem.entries.append(entry)
            }

            if let oldItem, oldItem.id != destinationItem.id {
                let hasRemainingEntries = oldItem.entries.contains { $0.id != entryID }
                if !hasRemainingEntries {
                    context.delete(oldItem)
                }
            }
        }

        entry.quantity = quantity
        entry.category = category
        entry.condition = condition
        entry.returnedAt = returnedAt
        entry.notes = cleanedNotes

        try context.save()
    }

    static func deleteEntry(_ entry: ReturnEntry, in context: ModelContext) throws {
        let entryID = entry.id
        let parentItem = entry.item

        if let parentItem {
            parentItem.entries.removeAll { $0.id == entryID }
        }
        entry.item = nil
        context.delete(entry)

        if let parentItem {
            let hasRemainingEntries = parentItem.entries.contains { $0.id != entryID }
            if !hasRemainingEntries {
                context.delete(parentItem)
            }
        }

        try context.save()
    }

    static func checkItemUpdateCollision(
        for item: ReturnItem,
        newPartNumber: String,
        newItemName: String,
        in context: ModelContext
    ) throws -> ItemUpdateCollision {
        try ensureItemExists(item, in: context)

        let cleanedPartNumber = ItemKeyNormalizer.normalizedPartNumber(newPartNumber)
        let cleanedItemName = ItemKeyNormalizer.cleanWhitespace(newItemName)

        guard let newKey = ItemKeyNormalizer.makeKey(
            partNumber: cleanedPartNumber,
            itemName: cleanedItemName
        ) else {
            throw ReturnRepositoryError.emptyIdentifier
        }

        if let existing = try fetchItem(
            byNormalizedKey: newKey,
            excluding: item.id,
            in: context
        ) {
            return .willMerge(into: existing)
        }

        return .none
    }

    @discardableResult
    static func updateOrMergeItem(
        _ item: ReturnItem,
        newPartNumber: String,
        newItemName: String,
        in context: ModelContext
    ) throws -> ReturnItem {
        try ensureItemExists(item, in: context)

        let cleanedPartNumber = ItemKeyNormalizer.normalizedPartNumber(newPartNumber)
        let cleanedItemName = ItemKeyNormalizer.cleanWhitespace(newItemName)

        guard let newKey = ItemKeyNormalizer.makeKey(
            partNumber: cleanedPartNumber,
            itemName: cleanedItemName
        ) else {
            throw ReturnRepositoryError.emptyIdentifier
        }

        if let target = try fetchItem(
            byNormalizedKey: newKey,
            excluding: item.id,
            in: context
        ) {
            let fallbackName = cleanedItemName.isEmpty
                ? ItemKeyNormalizer.cleanWhitespace(item.itemName)
                : cleanedItemName
            enrichBlankFields(
                on: target,
                partNumber: cleanedPartNumber,
                itemName: fallbackName
            )

            // Re-assign entries and empty the source relationship before deleting
            // so ReturnItem's `.cascade` delete rule never removes moved entries.
            let entriesToMove = Array(item.entries)
            for entry in entriesToMove {
                entry.item = target
            }
            item.entries.removeAll()
            for entry in entriesToMove {
                if entry.item?.id != target.id {
                    entry.item = target
                }
                if !target.entries.contains(where: { $0.id == entry.id }) {
                    target.entries.append(entry)
                }
            }

            context.delete(item)
            try context.save()
            return target
        }

        item.partNumber = cleanedPartNumber
        item.itemName = cleanedItemName
        item.normalizedKey = newKey

        try context.save()
        return item
    }

    static func pruneOrphanItems(in context: ModelContext) throws {
        let items = try context.fetch(FetchDescriptor<ReturnItem>())
        var didDelete = false
        for item in items where item.entries.isEmpty {
            context.delete(item)
            didDelete = true
        }
        if didDelete {
            try context.save()
        }
    }

    // MARK: - Private Helpers

    private static func resolveItemForLog(
        selectedItem: ReturnItem?,
        cleanedPartNumber: String,
        cleanedItemName: String,
        targetKey: String,
        in context: ModelContext
    ) throws -> ReturnItem {
        if let selectedItem, !selectedItem.isDeleted, selectedItem.modelContext === context {
            if selectedItem.normalizedKey == targetKey {
                enrichBlankFields(
                    on: selectedItem,
                    partNumber: cleanedPartNumber,
                    itemName: cleanedItemName
                )
                return selectedItem
            }

            if canEnrichSelectedItemWithPartNumber(
                selectedItem,
                cleanedPartNumber: cleanedPartNumber,
                cleanedItemName: cleanedItemName
            ) {
                if let existing = try fetchItem(
                    byNormalizedKey: targetKey,
                    excluding: selectedItem.id,
                    in: context
                ) {
                    let fallbackName = cleanedItemName.isEmpty
                        ? ItemKeyNormalizer.cleanWhitespace(selectedItem.itemName)
                        : cleanedItemName
                    enrichBlankFields(
                        on: existing,
                        partNumber: cleanedPartNumber,
                        itemName: fallbackName
                    )
                    return existing
                }

                selectedItem.partNumber = cleanedPartNumber
                if ItemKeyNormalizer.cleanWhitespace(selectedItem.itemName).isEmpty,
                   !cleanedItemName.isEmpty
                {
                    selectedItem.itemName = cleanedItemName
                }
                selectedItem.normalizedKey = targetKey
                return selectedItem
            }
        }

        return try resolveOrCreateItem(
            cleanedPartNumber: cleanedPartNumber,
            cleanedItemName: cleanedItemName,
            targetKey: targetKey,
            in: context
        )
    }

    private static func canEnrichSelectedItemWithPartNumber(
        _ selectedItem: ReturnItem,
        cleanedPartNumber: String,
        cleanedItemName: String
    ) -> Bool {
        guard ItemKeyNormalizer.cleanWhitespace(selectedItem.partNumber).isEmpty,
              !cleanedPartNumber.isEmpty
        else {
            return false
        }

        let existingName = ItemKeyNormalizer.cleanWhitespace(selectedItem.itemName).lowercased()
        if existingName.isEmpty {
            return true
        }
        return existingName == cleanedItemName.lowercased()
    }

    private static func resolveOrCreateItem(
        cleanedPartNumber: String,
        cleanedItemName: String,
        targetKey: String,
        in context: ModelContext
    ) throws -> ReturnItem {
        if let existing = try fetchItem(byNormalizedKey: targetKey, in: context) {
            enrichBlankFields(
                on: existing,
                partNumber: cleanedPartNumber,
                itemName: cleanedItemName
            )
            return existing
        }

        let newItem = ReturnItem(
            partNumber: cleanedPartNumber,
            itemName: cleanedItemName,
            normalizedKey: targetKey
        )
        context.insert(newItem)
        return newItem
    }

    private static func enrichBlankFields(
        on item: ReturnItem,
        partNumber cleanedPartNumber: String,
        itemName cleanedItemName: String
    ) {
        if ItemKeyNormalizer.cleanWhitespace(item.partNumber).isEmpty, !cleanedPartNumber.isEmpty {
            item.partNumber = cleanedPartNumber
        }
        if ItemKeyNormalizer.cleanWhitespace(item.itemName).isEmpty, !cleanedItemName.isEmpty {
            item.itemName = cleanedItemName
        }
    }

    private static func ensureItemExists(
        _ item: ReturnItem,
        in context: ModelContext
    ) throws {
        if item.isDeleted {
            throw ReturnRepositoryError.itemNotFound
        }

        let targetID = item.id
        let descriptor = FetchDescriptor<ReturnItem>(
            predicate: #Predicate<ReturnItem> { candidate in
                candidate.id == targetID
            }
        )
        let matches = try context.fetch(descriptor)
        if matches.isEmpty {
            throw ReturnRepositoryError.itemNotFound
        }
    }

    private static func fetchItem(
        byNormalizedKey key: String,
        excluding excludedID: UUID? = nil,
        in context: ModelContext
    ) throws -> ReturnItem? {
        let targetKey = key
        let descriptor = FetchDescriptor<ReturnItem>(
            predicate: #Predicate<ReturnItem> { item in
                item.normalizedKey == targetKey
            }
        )
        let matches = try context.fetch(descriptor)
        if let excludedID {
            return matches.first { $0.id != excludedID }
        }
        return matches.first
    }
}
