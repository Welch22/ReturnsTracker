#if DEBUG
import Foundation
import SwiftData

@MainActor
enum PreviewSampleData {
    private struct SeedEntry {
        let partNumber: String
        let itemName: String
        let quantity: Int
        let category: ReturnCategory
        let condition: ReturnCondition
        let daysAgo: Int
        let hoursOffset: Int
        let notes: String
    }

    static func makePreviewContainer() -> ModelContainer {
        let schema = Schema([ReturnItem.self, ReturnEntry.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)

        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            seed(into: container.mainContext)
            return container
        } catch {
            fatalError("Failed to create preview ModelContainer: \(error)")
        }
    }

    static func seed(into context: ModelContext, referenceDate: Date = .now) {
        let calendar = Calendar.current

        let seeds: [SeedEntry] = [
            SeedEntry(
                partNumber: "BP-4420",
                itemName: "Ceramic Brake Pads",
                quantity: 2,
                category: .distributionCenter,
                condition: .new,
                daysAgo: 0,
                hoursOffset: -1,
                notes: "Customer ordered wrong axle fitment; unopened boxes."
            ),
            SeedEntry(
                partNumber: "ALT-120A",
                itemName: "Remanufactured Alternator",
                quantity: 1,
                category: .core,
                condition: .usedOrDefective,
                daysAgo: 0,
                hoursOffset: -3,
                notes: "Original core returned in supplier carton."
            ),
            SeedEntry(
                partNumber: "OF-51515",
                itemName: "Spin-On Oil Filter",
                quantity: 4,
                category: .keptInStore,
                condition: .new,
                daysAgo: 1,
                hoursOffset: -2,
                notes: "Sealed stock returned to front shelf."
            ),
            SeedEntry(
                partNumber: "BAT-65AGM",
                itemName: "12V AGM Battery",
                quantity: 1,
                category: .warranty,
                condition: .usedOrDefective,
                daysAgo: 2,
                hoursOffset: -4,
                notes: "Failed load test under 24-month warranty."
            ),
            SeedEntry(
                partNumber: "BP-4420",
                itemName: "Ceramic Brake Pads",
                quantity: 1,
                category: .warranty,
                condition: .usedOrDefective,
                daysAgo: 4,
                hoursOffset: -1,
                notes: "Backing plate shim separated after 3 weeks."
            ),
            SeedEntry(
                partNumber: "ALT-120A",
                itemName: "Remanufactured Alternator",
                quantity: 1,
                category: .warranty,
                condition: .usedOrDefective,
                daysAgo: 6,
                hoursOffset: -5,
                notes: "Voltage regulator intermittent on bench test."
            ),
            SeedEntry(
                partNumber: "SP-904",
                itemName: "Iridium Spark Plug",
                quantity: 6,
                category: .keptInStore,
                condition: .new,
                daysAgo: 9,
                hoursOffset: -2,
                notes: "Unused tune-up set returned with receipt."
            ),
            SeedEntry(
                partNumber: "CAL-882R",
                itemName: "Rear Brake Caliper",
                quantity: 2,
                category: .core,
                condition: .usedOrDefective,
                daysAgo: 14,
                hoursOffset: -3,
                notes: "Matched pair of caliper cores."
            ),
            SeedEntry(
                partNumber: "WP-310",
                itemName: "Water Pump Assembly",
                quantity: 1,
                category: .distributionCenter,
                condition: .usedOrDefective,
                daysAgo: 19,
                hoursOffset: -4,
                notes: "Damaged flange discovered out of box; DC claim."
            ),
            SeedEntry(
                partNumber: "",
                itemName: "Shop Towels Box",
                quantity: 3,
                category: .keptInStore,
                condition: .new,
                daysAgo: 24,
                hoursOffset: -1,
                notes: "Over-ordered for commercial bay."
            ),
            SeedEntry(
                partNumber: "WS-22B",
                itemName: "",
                quantity: 2,
                category: .distributionCenter,
                condition: .new,
                daysAgo: 42,
                hoursOffset: -2,
                notes: "Seasonal wiper blade overstock return."
            ),
            SeedEntry(
                partNumber: "BAT-65AGM",
                itemName: "12V AGM Battery",
                quantity: 1,
                category: .core,
                condition: .usedOrDefective,
                daysAgo: 58,
                hoursOffset: -3,
                notes: "Standard battery core exchange."
            )
        ]

        for seed in seeds {
            let dayAdjusted = calendar.date(byAdding: .day, value: -seed.daysAgo, to: referenceDate) ?? referenceDate
            let timestamp = calendar.date(byAdding: .hour, value: seed.hoursOffset, to: dayAdjusted) ?? dayAdjusted

            try? ReturnRepository.logReturn(
                in: context,
                partNumber: seed.partNumber,
                itemName: seed.itemName,
                quantity: seed.quantity,
                category: seed.category,
                condition: seed.condition,
                returnedAt: timestamp,
                notes: seed.notes
            )
        }
    }
}
#endif
