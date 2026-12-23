import Foundation
import XCTest
@testable import ReturnsTracker

final class CSVExporterTests: XCTestCase {
    private var utcTimeZone: TimeZone {
        TimeZone(secondsFromGMT: 0)!
    }

    private func makeUTCDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utcTimeZone
        let components = DateComponents(
            calendar: calendar,
            timeZone: utcTimeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: 0
        )
        return components.date!
    }

    func testHistoryCSVHeadersAndFormatting() {
        // Use a late-December date with afternoon 24-hour time to catch YYYY vs yyyy and 12h locale bugs.
        let lateDecDate = makeUTCDate(year: 2025, month: 12, day: 29, hour: 14, minute: 5)
        let morningDate = makeUTCDate(year: 2026, month: 1, day: 4, hour: 9, minute: 30)

        let snapshots = [
            EntrySnapshot(
                itemID: UUID(),
                partNumber: "BP-4421",
                itemName: "Brake Pads",
                quantity: 2,
                category: .distributionCenter,
                condition: .new,
                returnedAt: lateDecDate,
                notes: "Wrong fitment"
            ),
            EntrySnapshot(
                itemID: UUID(),
                partNumber: "ALT-900",
                itemName: "Alternator",
                quantity: 1,
                category: .warranty,
                condition: .usedOrDefective,
                returnedAt: morningDate,
                notes: ""
            ),
        ]

        let csv = CSVExporter.exportHistoryCSV(snapshots: snapshots, timeZone: utcTimeZone)
        let lines = csv.components(separatedBy: "\n")

        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(
            lines[0],
            "Date,Part Number,Item Name,Quantity,Category,Condition,Notes"
        )
        XCTAssertEqual(
            lines[1],
            "2025-12-29 14:05,BP-4421,Brake Pads,2,Distribution Center,New,Wrong fitment"
        )
        XCTAssertEqual(
            lines[2],
            "2026-01-04 09:30,ALT-900,Alternator,1,Warranty,Used / Defective,"
        )

        let emptyCSV = CSVExporter.exportHistoryCSV(snapshots: [], timeZone: utcTimeZone)
        XCTAssertEqual(
            emptyCSV,
            "Date,Part Number,Item Name,Quantity,Category,Condition,Notes"
        )
    }

    func testSummaryCSVHeadersAndCounts() {
        let now = makeUTCDate(year: 2026, month: 12, day: 23, hour: 12, minute: 0)
        let rows = [
            ItemFrequencyRow(
                itemID: UUID(),
                partNumber: "BP-4421",
                itemName: "Brake Pads",
                totalUnits: 14,
                eventCount: 6,
                mostRecentDate: now,
                dcUnits: 5,
                storeUnits: 3,
                coreUnits: 2,
                warrantyUnits: 4,
                newUnits: 8,
                usedOrDefectiveUnits: 6
            ),
            ItemFrequencyRow(
                itemID: UUID(),
                partNumber: "",
                itemName: "Oil Filter",
                totalUnits: 3,
                eventCount: 2,
                mostRecentDate: now,
                dcUnits: 0,
                storeUnits: 3,
                coreUnits: 0,
                warrantyUnits: 0,
                newUnits: 3,
                usedOrDefectiveUnits: 0
            ),
        ]

        let csv = CSVExporter.exportSummaryCSV(rows: rows)
        let lines = csv.components(separatedBy: "\n")

        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(
            lines[0],
            "Part Number,Item Name,Total Quantity,Return Events,Distribution Center,Kept in Store,Core,Warranty,New Units,Used/Defective Units"
        )
        XCTAssertEqual(
            lines[1],
            "BP-4421,Brake Pads,14,6,5,3,2,4,8,6"
        )
        XCTAssertEqual(
            lines[2],
            ",Oil Filter,3,2,0,3,0,0,3,0"
        )

        let emptyCSV = CSVExporter.exportSummaryCSV(rows: [])
        XCTAssertEqual(
            emptyCSV,
            "Part Number,Item Name,Total Quantity,Return Events,Distribution Center,Kept in Store,Core,Warranty,New Units,Used/Defective Units"
        )
    }

    func testRFC4180EscapesCommasQuotesAndNewlines() {
        XCTAssertEqual(CSVExporter.escapeField("Pad, Front"), "\"Pad, Front\"")
        XCTAssertEqual(CSVExporter.escapeField("1/2\" Bolt"), "\"1/2\"\" Bolt\"")
        XCTAssertEqual(CSVExporter.escapeField("Line1\nLine2"), "\"Line1\nLine2\"")
        XCTAssertEqual(CSVExporter.escapeField("Line1\r\nLine2"), "\"Line1\r\nLine2\"")
        XCTAssertEqual(CSVExporter.escapeField("Line1\rLine2"), "\"Line1\rLine2\"")
        XCTAssertEqual(CSVExporter.escapeField("Plain Value"), "Plain Value")
        XCTAssertEqual(CSVExporter.escapeField(""), "")

        let date = makeUTCDate(year: 2026, month: 12, day: 23, hour: 8, minute: 0)
        let snapshot = EntrySnapshot(
            itemID: UUID(),
            partNumber: "1/2\" Bolt",
            itemName: "Pad, Front",
            quantity: 1,
            category: .keptInStore,
            condition: .new,
            returnedAt: date,
            notes: "Line1\nLine2"
        )
        let historyCSV = CSVExporter.exportHistoryCSV(snapshots: [snapshot], timeZone: utcTimeZone)
        XCTAssertEqual(
            historyCSV,
            "Date,Part Number,Item Name,Quantity,Category,Condition,Notes\n"
                + "2026-12-23 08:00,\"1/2\"\" Bolt\",\"Pad, Front\",1,Kept in Store,New,\"Line1\nLine2\""
        )
    }

    func testFilenameFormattingUsesExpectedPrefixAndPOSIXDate() {
        let lateDecDate = makeUTCDate(year: 2025, month: 12, day: 29, hour: 23, minute: 45)
        XCTAssertEqual(
            CSVExporter.filename(prefix: "returns-log", date: lateDecDate, timeZone: utcTimeZone),
            "returns-log-2025-12-29.csv"
        )
        XCTAssertEqual(
            CSVExporter.filename(prefix: "returns-summary", date: lateDecDate, timeZone: utcTimeZone),
            "returns-summary-2025-12-29.csv"
        )
    }

    func testCSVExportFileWritesUTF8ToUniqueSanitizedTemporaryPath() throws {
        XCTAssertEqual(
            CSVExportFile.sanitizedFilename("returns-log-2026-12-23.csv"),
            "returns-log-2026-12-23.csv"
        )
        XCTAssertEqual(
            CSVExportFile.sanitizedFilename("../../etc/passwd"),
            "passwd.csv"
        )
        XCTAssertEqual(
            CSVExportFile.sanitizedFilename("   "),
            "export.csv"
        )

        let baseDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "CSVExporterTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: baseDir)
        }

        let exportFile = CSVExportFile(
            filename: "returns-summary-2026-12-23.csv",
            content: "Part Number,Item Name\nBP-1,Brake Pads"
        )

        let firstURL = try exportFile.writeTemporaryFile(in: baseDir)
        let secondURL = try exportFile.writeTemporaryFile(in: baseDir)

        XCTAssertEqual(firstURL.lastPathComponent, "returns-summary-2026-12-23.csv")
        XCTAssertEqual(secondURL.lastPathComponent, "returns-summary-2026-12-23.csv")
        XCTAssertNotEqual(firstURL.deletingLastPathComponent(), secondURL.deletingLastPathComponent())

        let writtenData = try Data(contentsOf: firstURL)
        XCTAssertEqual(String(data: writtenData, encoding: .utf8), exportFile.content)
    }

    func testCSVExportFileEvaluatesContentProviderLazily() throws {
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0

            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return value
            }

            func increment() {
                lock.lock()
                value += 1
                lock.unlock()
            }
        }

        let baseDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "CSVExporterLazyTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: baseDir)
        }

        let counter = Counter()
        let expectedCSV = "Part Number,Item Name\nBP-4421,Brake Pads"
        let exportFile = CSVExportFile(filename: "lazy-export.csv") {
            counter.increment()
            return expectedCSV
        }

        // Closure must NOT be evaluated during initialization (e.g. while SwiftUI builds ShareLink).
        XCTAssertEqual(counter.count, 0)

        let fileURL = try exportFile.writeTemporaryFile(in: baseDir)
        XCTAssertEqual(counter.count, 1)

        let writtenData = try Data(contentsOf: fileURL)
        XCTAssertEqual(String(data: writtenData, encoding: .utf8), expectedCSV)

        XCTAssertEqual(exportFile.content, expectedCSV)
        XCTAssertEqual(counter.count, 2)
    }
}
