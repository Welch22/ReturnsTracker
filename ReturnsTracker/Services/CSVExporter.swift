import CoreTransferable
import Foundation
import UniformTypeIdentifiers

enum CSVExporter {
    static let historyHeader = "Date,Part Number,Item Name,Quantity,Category,Condition,Notes"
    static let summaryHeader = "Part Number,Item Name,Total Quantity,Return Events,Distribution Center,Kept in Store,Core,Warranty,New Units,Used/Defective Units"

    static func escapeField(_ value: String) -> String {
        let needsQuoting = value.utf8.contains { byte in
            byte == UInt8(ascii: ",")
                || byte == UInt8(ascii: "\"")
                || byte == UInt8(ascii: "\n")
                || byte == UInt8(ascii: "\r")
        }

        guard needsQuoting else {
            return value
        }

        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    static func exportHistoryCSV(
        snapshots: [EntrySnapshot],
        timeZone: TimeZone = .current
    ) -> String {
        let dateFormatter = makeDateFormatter(format: "yyyy-MM-dd HH:mm", timeZone: timeZone)
        var lines: [String] = [historyHeader]
        lines.reserveCapacity(snapshots.count + 1)

        for snapshot in snapshots {
            let fields = [
                dateFormatter.string(from: snapshot.returnedAt),
                snapshot.partNumber,
                snapshot.itemName,
                String(snapshot.quantity),
                snapshot.category.displayName,
                snapshot.condition.displayName,
                snapshot.notes,
            ]
            lines.append(fields.map(escapeField).joined(separator: ","))
        }

        return lines.joined(separator: "\n")
    }

    static func exportSummaryCSV(rows: [ItemFrequencyRow]) -> String {
        var lines: [String] = [summaryHeader]
        lines.reserveCapacity(rows.count + 1)

        for row in rows {
            let fields = [
                row.partNumber,
                row.itemName,
                String(row.totalUnits),
                String(row.eventCount),
                String(row.dcUnits),
                String(row.storeUnits),
                String(row.coreUnits),
                String(row.warrantyUnits),
                String(row.newUnits),
                String(row.usedOrDefectiveUnits),
            ]
            lines.append(fields.map(escapeField).joined(separator: ","))
        }

        return lines.joined(separator: "\n")
    }

    static func filename(
        prefix: String,
        date: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let dateString = makeDateFormatter(format: "yyyy-MM-dd", timeZone: timeZone).string(from: date)
        let cleanedPrefix = prefix
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        let safePrefix = cleanedPrefix.isEmpty ? "export" : cleanedPrefix
        return "\(safePrefix)-\(dateString).csv"
    }

    private static func makeDateFormatter(format: String, timeZone: TimeZone) -> DateFormatter {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}

struct CSVExportFile: Transferable, Sendable {
    let filename: String
    private let contentProvider: @Sendable () -> String

    init(
        filename: String,
        contentProvider: @escaping @Sendable () -> String
    ) {
        self.filename = filename
        self.contentProvider = contentProvider
    }

    init(filename: String, content: String) {
        self.init(filename: filename) { content }
    }

    var content: String {
        contentProvider()
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let fileURL = try file.writeTemporaryFile()
            return SentTransferredFile(fileURL)
        }
    }

    static func sanitizedFilename(_ rawFilename: String) -> String {
        let trimmed = rawFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        let lastSegment = trimmed
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .last
            .map(String.init) ?? ""

        let cleanedScalars = lastSegment.unicodeScalars.filter { scalar in
            scalar.value >= 0x20 && scalar.value != 0x3A && scalar.value != 0x7F
        }
        var candidate = String(String.UnicodeScalarView(cleanedScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        while candidate.hasPrefix(".") {
            candidate.removeFirst()
        }

        if candidate.isEmpty {
            return "export.csv"
        }

        if !candidate.lowercased().hasSuffix(".csv") {
            candidate += ".csv"
        }

        return candidate
    }

    func writeTemporaryFile(
        in baseDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> URL {
        let exportDirectory = baseDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: exportDirectory,
            withIntermediateDirectories: true
        )
        let fileURL = exportDirectory.appendingPathComponent(
            Self.sanitizedFilename(filename),
            isDirectory: false
        )
        try Data(contentProvider().utf8).write(to: fileURL, options: .atomic)
        return fileURL
    }
}
