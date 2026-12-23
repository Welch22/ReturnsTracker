import Foundation

struct EntrySnapshot: Identifiable, Equatable, Sendable {
    let id: UUID
    let itemID: UUID
    let partNumber: String
    let itemName: String
    let quantity: Int
    let category: ReturnCategory
    let condition: ReturnCondition
    let returnedAt: Date
    let notes: String

    init(
        id: UUID = UUID(),
        itemID: UUID,
        partNumber: String,
        itemName: String,
        quantity: Int,
        category: ReturnCategory,
        condition: ReturnCondition,
        returnedAt: Date,
        notes: String = ""
    ) {
        self.id = id
        self.itemID = itemID
        self.partNumber = partNumber
        self.itemName = itemName
        self.quantity = quantity
        self.category = category
        self.condition = condition
        self.returnedAt = returnedAt
        self.notes = notes
    }

    init?(entry: ReturnEntry) {
        guard !entry.isDeleted,
              entry.modelContext != nil,
              let item = entry.item,
              !item.isDeleted,
              item.modelContext != nil
        else {
            return nil
        }

        self.id = entry.id
        self.itemID = item.id
        self.partNumber = item.partNumber
        self.itemName = item.itemName
        self.quantity = entry.quantity
        self.category = entry.category
        self.condition = entry.condition
        self.returnedAt = entry.returnedAt
        self.notes = entry.notes
    }
}

struct CategoryCount: Identifiable, Equatable, Sendable {
    let category: ReturnCategory
    let units: Int

    var id: String { category.id }
}

struct ItemFrequencyRow: Identifiable, Equatable, Sendable {
    let itemID: UUID
    let partNumber: String
    let itemName: String
    let totalUnits: Int
    let eventCount: Int
    let mostRecentDate: Date
    let dcUnits: Int
    let storeUnits: Int
    let coreUnits: Int
    let warrantyUnits: Int
    let newUnits: Int
    let usedOrDefectiveUnits: Int

    var id: UUID { itemID }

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
}

struct InsightsReport: Equatable, Sendable {
    let totalUnits: Int
    let totalEvents: Int
    let uniqueItems: Int
    let categoryBreakdown: [CategoryCount]
    let rankedItems: [ItemFrequencyRow]
}

enum InsightsAggregator {
    static func cutoffDate(
        for timeframe: InsightsTimeframe,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        guard let days = timeframe.dayCount else {
            return nil
        }

        let startOfToday = calendar.startOfDay(for: now)
        let dayOffset = -(max(days, 1) - 1)
        return calendar.date(byAdding: .day, value: dayOffset, to: startOfToday)
    }

    static func filterSnapshots(
        _ snapshots: [EntrySnapshot],
        timeframe: InsightsTimeframe,
        focus: InsightsFocusFilter,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EntrySnapshot] {
        let cutoff = cutoffDate(for: timeframe, now: now, calendar: calendar)

        return snapshots.filter { snapshot in
            if let cutoff, snapshot.returnedAt < cutoff {
                return false
            }

            return focus.matches(category: snapshot.category, condition: snapshot.condition)
        }
    }

    static func buildReport(
        from snapshots: [EntrySnapshot],
        timeframe: InsightsTimeframe,
        focus: InsightsFocusFilter,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> InsightsReport {
        let filtered = filterSnapshots(
            snapshots,
            timeframe: timeframe,
            focus: focus,
            now: now,
            calendar: calendar
        )

        var totalUnits = 0
        var unitsByCategory: [ReturnCategory: Int] = [:]

        for snapshot in filtered {
            totalUnits += snapshot.quantity
            unitsByCategory[snapshot.category, default: 0] += snapshot.quantity
        }

        let categoryBreakdown = ReturnCategory.allCases.map { category in
            CategoryCount(category: category, units: unitsByCategory[category, default: 0])
        }

        let groupedByItem = Dictionary(grouping: filtered, by: \.itemID)
        let rankedItems = groupedByItem
            .compactMap { itemID, group in
                makeRow(for: itemID, from: group)
            }
            .sorted { lhs, rhs in
                if lhs.totalUnits != rhs.totalUnits {
                    return lhs.totalUnits > rhs.totalUnits
                }
                if lhs.eventCount != rhs.eventCount {
                    return lhs.eventCount > rhs.eventCount
                }
                if lhs.mostRecentDate != rhs.mostRecentDate {
                    return lhs.mostRecentDate > rhs.mostRecentDate
                }
                let lhsLabel = lhs.primaryLabel.lowercased()
                let rhsLabel = rhs.primaryLabel.lowercased()
                if lhsLabel != rhsLabel {
                    return lhsLabel < rhsLabel
                }
                return lhs.itemID.uuidString < rhs.itemID.uuidString
            }

        return InsightsReport(
            totalUnits: totalUnits,
            totalEvents: filtered.count,
            uniqueItems: rankedItems.count,
            categoryBreakdown: categoryBreakdown,
            rankedItems: rankedItems
        )
    }

    static func buildItemStats(
        for itemID: UUID,
        from snapshots: [EntrySnapshot],
        timeframe: InsightsTimeframe,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (inTimeframe: ItemFrequencyRow?, allTime: ItemFrequencyRow?) {
        let itemSnapshots = snapshots.filter { $0.itemID == itemID }
        guard !itemSnapshots.isEmpty else {
            return (inTimeframe: nil, allTime: nil)
        }

        let allTimeRow = makeRow(for: itemID, from: itemSnapshots)
        let timeframeSnapshots = filterSnapshots(
            itemSnapshots,
            timeframe: timeframe,
            focus: .all,
            now: now,
            calendar: calendar
        )
        let inTimeframeRow = makeRow(for: itemID, from: timeframeSnapshots)

        return (inTimeframe: inTimeframeRow, allTime: allTimeRow)
    }

    private static func makeRow(
        for itemID: UUID,
        from group: [EntrySnapshot]
    ) -> ItemFrequencyRow? {
        guard let latestSnapshot = group.max(by: { lhs, rhs in
            if lhs.returnedAt != rhs.returnedAt {
                return lhs.returnedAt < rhs.returnedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }) else {
            return nil
        }

        var totalUnits = 0
        var dcUnits = 0
        var storeUnits = 0
        var coreUnits = 0
        var warrantyUnits = 0
        var newUnits = 0
        var usedOrDefectiveUnits = 0

        for snapshot in group {
            totalUnits += snapshot.quantity

            switch snapshot.category {
            case .distributionCenter:
                dcUnits += snapshot.quantity
            case .keptInStore:
                storeUnits += snapshot.quantity
            case .core:
                coreUnits += snapshot.quantity
            case .warranty:
                warrantyUnits += snapshot.quantity
            }

            switch snapshot.condition {
            case .new:
                newUnits += snapshot.quantity
            case .usedOrDefective:
                usedOrDefectiveUnits += snapshot.quantity
            }
        }

        return ItemFrequencyRow(
            itemID: itemID,
            partNumber: latestSnapshot.partNumber,
            itemName: latestSnapshot.itemName,
            totalUnits: totalUnits,
            eventCount: group.count,
            mostRecentDate: latestSnapshot.returnedAt,
            dcUnits: dcUnits,
            storeUnits: storeUnits,
            coreUnits: coreUnits,
            warrantyUnits: warrantyUnits,
            newUnits: newUnits,
            usedOrDefectiveUnits: usedOrDefectiveUnits
        )
    }
}
