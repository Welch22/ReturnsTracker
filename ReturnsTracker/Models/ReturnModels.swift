import Foundation
import SwiftData

@Model
final class ReturnItem {
    var id: UUID
    var partNumber: String
    var itemName: String
    @Attribute(.unique) var normalizedKey: String
    var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \ReturnEntry.item)
    var entries: [ReturnEntry] = []

    init(
        id: UUID = UUID(),
        partNumber: String = "",
        itemName: String = "",
        normalizedKey: String,
        createdAt: Date = .now,
        entries: [ReturnEntry] = []
    ) {
        self.id = id
        self.partNumber = partNumber
        self.itemName = itemName
        self.normalizedKey = normalizedKey
        self.createdAt = createdAt
        self.entries = entries
    }

    var primaryLabel: String {
        let cleanedName = ItemKeyNormalizer.cleanWhitespace(itemName)
        if !cleanedName.isEmpty {
            return cleanedName
        }

        let cleanedPartNumber = ItemKeyNormalizer.cleanWhitespace(partNumber)
        if !cleanedPartNumber.isEmpty {
            return cleanedPartNumber
        }

        return "Unnamed Item"
    }

    var secondaryLabel: String? {
        let cleanedName = ItemKeyNormalizer.cleanWhitespace(itemName)
        let cleanedPartNumber = ItemKeyNormalizer.cleanWhitespace(partNumber)

        guard !cleanedName.isEmpty, !cleanedPartNumber.isEmpty else {
            return nil
        }

        return cleanedPartNumber
    }

    var compactLabel: String {
        let cleanedPartNumber = ItemKeyNormalizer.cleanWhitespace(partNumber)
        let cleanedName = ItemKeyNormalizer.cleanWhitespace(itemName)

        switch (cleanedPartNumber.isEmpty, cleanedName.isEmpty) {
        case (false, false):
            return "\(cleanedPartNumber) · \(cleanedName)"
        case (false, true):
            return cleanedPartNumber
        case (true, false):
            return cleanedName
        case (true, true):
            return "Unnamed Item"
        }
    }
}

@Model
final class ReturnEntry {
    var id: UUID
    var item: ReturnItem?
    var quantity: Int
    var categoryRawValue: String
    var conditionRawValue: String
    var returnedAt: Date
    var notes: String

    init(
        id: UUID = UUID(),
        item: ReturnItem? = nil,
        quantity: Int = 1,
        category: ReturnCategory,
        condition: ReturnCondition? = nil,
        returnedAt: Date = .now,
        notes: String = ""
    ) {
        self.id = id
        self.item = item
        self.quantity = quantity
        self.categoryRawValue = category.rawValue
        self.conditionRawValue = (condition ?? category.defaultCondition).rawValue
        self.returnedAt = returnedAt
        self.notes = notes
    }

    var category: ReturnCategory {
        get {
            ReturnCategory(rawValue: categoryRawValue) ?? .distributionCenter
        }
        set {
            categoryRawValue = newValue.rawValue
        }
    }

    var condition: ReturnCondition {
        get {
            ReturnCondition(rawValue: conditionRawValue) ?? category.defaultCondition
        }
        set {
            conditionRawValue = newValue.rawValue
        }
    }
}
