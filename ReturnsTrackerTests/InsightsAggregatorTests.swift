import Foundation
import XCTest
@testable import ReturnsTracker

final class InsightsAggregatorTests: XCTestCase {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 12,
        minute: Int = 0,
        second: Int = 0
    ) -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: utcCalendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        return components.date!
    }

    private func makeSnapshot(
        itemID: UUID = UUID(),
        partNumber: String = "BP-100",
        itemName: String = "Brake Pads",
        quantity: Int = 1,
        category: ReturnCategory = .distributionCenter,
        condition: ReturnCondition? = nil,
        returnedAt: Date,
        notes: String = ""
    ) -> EntrySnapshot {
        EntrySnapshot(
            itemID: itemID,
            partNumber: partNumber,
            itemName: itemName,
            quantity: quantity,
            category: category,
            condition: condition ?? category.defaultCondition,
            returnedAt: returnedAt,
            notes: notes
        )
    }

    func testTimeframeCutoffIncludesStartOfDayForNDays() {
        let now = makeDate(year: 2026, month: 12, day: 23, hour: 15, minute: 30)
        let expectedSevenDayCutoff = makeDate(year: 2026, month: 12, day: 17, hour: 0, minute: 0)
        let expectedThirtyDayCutoff = makeDate(year: 2026, month: 11, day: 24, hour: 0, minute: 0)
        let expectedNinetyDayCutoff = makeDate(year: 2026, month: 9, day: 25, hour: 0, minute: 0)

        XCTAssertEqual(
            InsightsAggregator.cutoffDate(for: .sevenDays, now: now, calendar: utcCalendar),
            expectedSevenDayCutoff
        )
        XCTAssertEqual(
            InsightsAggregator.cutoffDate(for: .thirtyDays, now: now, calendar: utcCalendar),
            expectedThirtyDayCutoff
        )
        XCTAssertEqual(
            InsightsAggregator.cutoffDate(for: .ninetyDays, now: now, calendar: utcCalendar),
            expectedNinetyDayCutoff
        )
        XCTAssertNil(
            InsightsAggregator.cutoffDate(for: .allTime, now: now, calendar: utcCalendar)
        )

        let todayEntry = makeSnapshot(
            partNumber: "TODAY",
            itemName: "Today Entry",
            returnedAt: makeDate(year: 2026, month: 12, day: 23, hour: 9, minute: 15)
        )
        let sixDaysAgoStartOfDay = makeSnapshot(
            partNumber: "DAY-6",
            itemName: "Six Days Ago Start",
            returnedAt: makeDate(year: 2026, month: 12, day: 17, hour: 0, minute: 0, second: 0)
        )
        let sevenDaysAgoEndOfDay = makeSnapshot(
            partNumber: "DAY-7",
            itemName: "Seven Days Ago End",
            returnedAt: makeDate(year: 2026, month: 12, day: 16, hour: 23, minute: 59, second: 59)
        )
        let eightDaysAgo = makeSnapshot(
            partNumber: "DAY-8",
            itemName: "Eight Days Ago",
            returnedAt: makeDate(year: 2026, month: 12, day: 15, hour: 12, minute: 0)
        )

        let allSnapshots = [todayEntry, sixDaysAgoStartOfDay, sevenDaysAgoEndOfDay, eightDaysAgo]

        let sevenDayFiltered = InsightsAggregator.filterSnapshots(
            allSnapshots,
            timeframe: .sevenDays,
            focus: .all,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertEqual(sevenDayFiltered, [todayEntry, sixDaysAgoStartOfDay])

        let allTimeFiltered = InsightsAggregator.filterSnapshots(
            allSnapshots,
            timeframe: .allTime,
            focus: .all,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertEqual(allTimeFiltered, allSnapshots)
    }

    func testFocusFilterReturnedAsNewMatchesAcrossCategories() {
        let now = makeDate(year: 2026, month: 12, day: 23)

        let storeNew = makeSnapshot(
            partNumber: "ST-1",
            itemName: "Store New",
            category: .keptInStore,
            condition: .new,
            returnedAt: now
        )
        let dcNew = makeSnapshot(
            partNumber: "DC-1",
            itemName: "DC New",
            category: .distributionCenter,
            condition: .new,
            returnedAt: now
        )
        let storeUsed = makeSnapshot(
            partNumber: "ST-2",
            itemName: "Store Defective",
            category: .keptInStore,
            condition: .usedOrDefective,
            returnedAt: now
        )
        let dcUsed = makeSnapshot(
            partNumber: "DC-2",
            itemName: "DC Defective",
            category: .distributionCenter,
            condition: .usedOrDefective,
            returnedAt: now
        )
        let warrantyUsed = makeSnapshot(
            partNumber: "WR-1",
            itemName: "Warranty Defective",
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: now
        )

        let filtered = InsightsAggregator.filterSnapshots(
            [storeNew, dcNew, storeUsed, dcUsed, warrantyUsed],
            timeframe: .allTime,
            focus: .returnedAsNew,
            now: now,
            calendar: utcCalendar
        )

        XCTAssertEqual(filtered, [storeNew, dcNew])
    }

    func testFocusFilterWarrantiesMatchesOnlyWarrantyCategory() {
        let now = makeDate(year: 2026, month: 12, day: 23)

        let warrantyUsed = makeSnapshot(
            partNumber: "WR-1",
            itemName: "Alternator",
            category: .warranty,
            condition: .usedOrDefective,
            returnedAt: now
        )
        let warrantyNew = makeSnapshot(
            partNumber: "WR-2",
            itemName: "Starter",
            category: .warranty,
            condition: .new,
            returnedAt: now
        )
        let dcNew = makeSnapshot(
            partNumber: "DC-1",
            itemName: "Brake Pads",
            category: .distributionCenter,
            condition: .new,
            returnedAt: now
        )
        let coreUsed = makeSnapshot(
            partNumber: "CR-1",
            itemName: "Battery Core",
            category: .core,
            condition: .usedOrDefective,
            returnedAt: now
        )
        let storeNew = makeSnapshot(
            partNumber: "ST-1",
            itemName: "Wiper Blade",
            category: .keptInStore,
            condition: .new,
            returnedAt: now
        )

        let allSnapshots = [warrantyUsed, warrantyNew, dcNew, coreUsed, storeNew]

        let warranties = InsightsAggregator.filterSnapshots(
            allSnapshots,
            timeframe: .allTime,
            focus: .warranties,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertEqual(warranties, [warrantyUsed, warrantyNew])

        XCTAssertEqual(
            InsightsAggregator.filterSnapshots(
                allSnapshots,
                timeframe: .allTime,
                focus: .distributionCenter,
                now: now,
                calendar: utcCalendar
            ),
            [dcNew]
        )
        XCTAssertEqual(
            InsightsAggregator.filterSnapshots(
                allSnapshots,
                timeframe: .allTime,
                focus: .keptInStore,
                now: now,
                calendar: utcCalendar
            ),
            [storeNew]
        )
        XCTAssertEqual(
            InsightsAggregator.filterSnapshots(
                allSnapshots,
                timeframe: .allTime,
                focus: .cores,
                now: now,
                calendar: utcCalendar
            ),
            [coreUsed]
        )
    }

    func testRankingSortsByTotalUnitsThenEventCountThenMostRecent() {
        let now = makeDate(year: 2026, month: 12, day: 23, hour: 18)
        let itemTopUnits = UUID()
        let itemMoreEvents = UUID()
        let itemNewerTie = UUID()
        let itemOlderTie = UUID()
        let itemFilteredOut = UUID()

        let snapshots = [
            // Highest total units: 6 units in 1 event
            makeSnapshot(
                itemID: itemTopUnits,
                partNumber: "TOP-1",
                itemName: "Top Units Item",
                quantity: 6,
                category: .distributionCenter,
                condition: .new,
                returnedAt: makeDate(year: 2026, month: 12, day: 18)
            ),
            // Tie at 4 units, 2 events (beats 4 units, 1 event)
            makeSnapshot(
                itemID: itemMoreEvents,
                partNumber: "EVT-2",
                itemName: "Two Events Item",
                quantity: 2,
                category: .keptInStore,
                condition: .new,
                returnedAt: makeDate(year: 2026, month: 12, day: 19)
            ),
            makeSnapshot(
                itemID: itemMoreEvents,
                partNumber: "EVT-2",
                itemName: "Two Events Item",
                quantity: 2,
                category: .keptInStore,
                condition: .new,
                returnedAt: makeDate(year: 2026, month: 12, day: 20)
            ),
            // Tie at 4 units, 1 event, newer date (Dec 22)
            makeSnapshot(
                itemID: itemNewerTie,
                partNumber: "REC-NEW",
                itemName: "Newer Tie Item",
                quantity: 4,
                category: .distributionCenter,
                condition: .new,
                returnedAt: makeDate(year: 2026, month: 12, day: 22)
            ),
            // Tie at 4 units, 1 event, older date (Dec 21)
            makeSnapshot(
                itemID: itemOlderTie,
                partNumber: "REC-OLD",
                itemName: "Older Tie Item",
                quantity: 4,
                category: .distributionCenter,
                condition: .new,
                returnedAt: makeDate(year: 2026, month: 12, day: 21)
            ),
            // Outside 7D window (0 matching entries -> must be omitted)
            makeSnapshot(
                itemID: itemFilteredOut,
                partNumber: "OLD-0",
                itemName: "Filtered Out Item",
                quantity: 50,
                category: .distributionCenter,
                condition: .new,
                returnedAt: makeDate(year: 2026, month: 12, day: 1)
            ),
        ]

        let report = InsightsAggregator.buildReport(
            from: snapshots,
            timeframe: .sevenDays,
            focus: .all,
            now: now,
            calendar: utcCalendar
        )

        XCTAssertEqual(report.totalUnits, 18)
        XCTAssertEqual(report.totalEvents, 5)
        XCTAssertEqual(report.uniqueItems, 4)
        XCTAssertEqual(
            report.rankedItems.map(\.itemID),
            [itemTopUnits, itemMoreEvents, itemNewerTie, itemOlderTie]
        )
        XCTAssertFalse(report.rankedItems.contains { $0.itemID == itemFilteredOut })
    }

    func testCategoryBreakdownSumsUnitsAcrossAllFourBuckets() {
        let now = makeDate(year: 2026, month: 12, day: 23)
        let itemID = UUID()

        let snapshots = [
            makeSnapshot(
                itemID: itemID,
                partNumber: "MIX-1",
                itemName: "Mixed Part",
                quantity: 5,
                category: .distributionCenter,
                condition: .new,
                returnedAt: now
            ),
            makeSnapshot(
                itemID: itemID,
                partNumber: "MIX-1",
                itemName: "Mixed Part",
                quantity: 3,
                category: .keptInStore,
                condition: .new,
                returnedAt: now
            ),
            makeSnapshot(
                itemID: itemID,
                partNumber: "MIX-1",
                itemName: "Mixed Part",
                quantity: 2,
                category: .core,
                condition: .usedOrDefective,
                returnedAt: now
            ),
            makeSnapshot(
                itemID: itemID,
                partNumber: "MIX-1",
                itemName: "Mixed Part",
                quantity: 4,
                category: .warranty,
                condition: .usedOrDefective,
                returnedAt: now
            ),
        ]

        let report = InsightsAggregator.buildReport(
            from: snapshots,
            timeframe: .allTime,
            focus: .all,
            now: now,
            calendar: utcCalendar
        )

        XCTAssertEqual(report.totalUnits, 14)
        XCTAssertEqual(report.categoryBreakdown.count, 4)
        XCTAssertEqual(
            report.categoryBreakdown,
            [
                CategoryCount(category: .distributionCenter, units: 5),
                CategoryCount(category: .keptInStore, units: 3),
                CategoryCount(category: .core, units: 2),
                CategoryCount(category: .warranty, units: 4),
            ]
        )
        XCTAssertEqual(
            report.categoryBreakdown.reduce(0) { $0 + $1.units },
            report.totalUnits
        )

        // Even with empty snapshots, all 4 buckets are returned with 0 units.
        let emptyReport = InsightsAggregator.buildReport(
            from: [],
            timeframe: .sevenDays,
            focus: .all,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertEqual(emptyReport.totalUnits, 0)
        XCTAssertEqual(emptyReport.totalEvents, 0)
        XCTAssertEqual(emptyReport.uniqueItems, 0)
        XCTAssertEqual(emptyReport.rankedItems, [])
        XCTAssertEqual(
            emptyReport.categoryBreakdown,
            ReturnCategory.allCases.map { CategoryCount(category: $0, units: 0) }
        )
    }

    func testBuildItemStatsSeparatesInTimeframeAndAllTime() {
        let now = makeDate(year: 2026, month: 12, day: 23, hour: 10)
        let targetID = UUID()
        let otherID = UUID()

        let recentDate = makeDate(year: 2026, month: 12, day: 22, hour: 14)
        let oldDate = makeDate(year: 2026, month: 11, day: 1, hour: 9)

        let snapshots = [
            makeSnapshot(
                itemID: targetID,
                partNumber: "ALT-900",
                itemName: "Alternator",
                quantity: 2,
                category: .warranty,
                condition: .usedOrDefective,
                returnedAt: recentDate
            ),
            makeSnapshot(
                itemID: targetID,
                partNumber: "ALT-900",
                itemName: "Alternator",
                quantity: 3,
                category: .core,
                condition: .usedOrDefective,
                returnedAt: oldDate
            ),
            makeSnapshot(
                itemID: otherID,
                partNumber: "BP-100",
                itemName: "Brake Pads",
                quantity: 10,
                category: .distributionCenter,
                condition: .new,
                returnedAt: recentDate
            ),
        ]

        let stats = InsightsAggregator.buildItemStats(
            for: targetID,
            from: snapshots,
            timeframe: .sevenDays,
            now: now,
            calendar: utcCalendar
        )

        XCTAssertEqual(stats.inTimeframe?.totalUnits, 2)
        XCTAssertEqual(stats.inTimeframe?.eventCount, 1)
        XCTAssertEqual(stats.inTimeframe?.warrantyUnits, 2)
        XCTAssertEqual(stats.inTimeframe?.coreUnits, 0)
        XCTAssertEqual(stats.inTimeframe?.mostRecentDate, recentDate)

        XCTAssertEqual(stats.allTime?.totalUnits, 5)
        XCTAssertEqual(stats.allTime?.eventCount, 2)
        XCTAssertEqual(stats.allTime?.warrantyUnits, 2)
        XCTAssertEqual(stats.allTime?.coreUnits, 3)
        XCTAssertEqual(stats.allTime?.usedOrDefectiveUnits, 5)
        XCTAssertEqual(stats.allTime?.newUnits, 0)
        XCTAssertEqual(stats.allTime?.mostRecentDate, recentDate)

        // When target only has entries older than timeframe, inTimeframe is nil while allTime is populated.
        let oldOnlyID = UUID()
        let oldOnlySnapshots = [
            makeSnapshot(
                itemID: oldOnlyID,
                partNumber: "OLD-1",
                itemName: "Legacy Rotor",
                quantity: 4,
                category: .keptInStore,
                condition: .new,
                returnedAt: oldDate
            ),
        ]
        let oldOnlyStats = InsightsAggregator.buildItemStats(
            for: oldOnlyID,
            from: oldOnlySnapshots,
            timeframe: .sevenDays,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertNil(oldOnlyStats.inTimeframe)
        XCTAssertEqual(oldOnlyStats.allTime?.totalUnits, 4)

        // Unknown item returns (nil, nil).
        let missingStats = InsightsAggregator.buildItemStats(
            for: UUID(),
            from: snapshots,
            timeframe: .allTime,
            now: now,
            calendar: utcCalendar
        )
        XCTAssertNil(missingStats.inTimeframe)
        XCTAssertNil(missingStats.allTime)
    }

    func testItemFrequencyRowLabelsAndEntrySnapshotSkipsMissingItem() {
        let now = makeDate(year: 2026, month: 12, day: 23)

        let both = ItemFrequencyRow(
            itemID: UUID(),
            partNumber: " BP-4421 ",
            itemName: " Brake Pads ",
            totalUnits: 3,
            eventCount: 2,
            mostRecentDate: now,
            dcUnits: 2,
            storeUnits: 1,
            coreUnits: 0,
            warrantyUnits: 0,
            newUnits: 3,
            usedOrDefectiveUnits: 0
        )
        XCTAssertEqual(both.primaryLabel, "Brake Pads")
        XCTAssertEqual(both.secondaryLabel, "BP-4421")

        let partOnly = ItemFrequencyRow(
            itemID: UUID(),
            partNumber: "BP-4421",
            itemName: "   ",
            totalUnits: 1,
            eventCount: 1,
            mostRecentDate: now,
            dcUnits: 1,
            storeUnits: 0,
            coreUnits: 0,
            warrantyUnits: 0,
            newUnits: 1,
            usedOrDefectiveUnits: 0
        )
        XCTAssertEqual(partOnly.primaryLabel, "BP-4421")
        XCTAssertNil(partOnly.secondaryLabel)

        let nameOnly = ItemFrequencyRow(
            itemID: UUID(),
            partNumber: "",
            itemName: "Oil Filter",
            totalUnits: 1,
            eventCount: 1,
            mostRecentDate: now,
            dcUnits: 0,
            storeUnits: 1,
            coreUnits: 0,
            warrantyUnits: 0,
            newUnits: 1,
            usedOrDefectiveUnits: 0
        )
        XCTAssertEqual(nameOnly.primaryLabel, "Oil Filter")
        XCTAssertNil(nameOnly.secondaryLabel)

        let orphanEntry = ReturnEntry(quantity: 1, category: .core)
        XCTAssertNil(EntrySnapshot(entry: orphanEntry))

        let detachedItem = ReturnItem(
            partNumber: "DET-1",
            itemName: "Detached Part",
            normalizedKey: "PN:DET-1"
        )
        let detachedEntry = ReturnEntry(item: detachedItem, quantity: 2, category: .warranty)
        XCTAssertNil(EntrySnapshot(entry: detachedEntry))
    }
}
