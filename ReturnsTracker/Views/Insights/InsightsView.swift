import Charts
import Foundation
import SwiftData
import SwiftUI

struct InsightsView: View {
    private struct BreakdownPillItem: Identifiable {
        let id: String
        let text: String
        let tint: Color
    }

    @Query(sort: \ReturnEntry.returnedAt, order: .reverse) private var entries: [ReturnEntry]
    @Query private var items: [ReturnItem]

    @State private var selectedTimeframe: InsightsTimeframe = .thirtyDays
    @State private var selectedFocus: InsightsFocusFilter = .all

    private var snapshots: [EntrySnapshot] {
        entries
            .filter { entry in
                guard !entry.isDeleted,
                      entry.modelContext != nil,
                      let item = entry.item,
                      !item.isDeleted,
                      item.modelContext != nil
                else {
                    return false
                }
                return true
            }
            .compactMap(EntrySnapshot.init(entry:))
    }

    private var report: InsightsReport {
        InsightsAggregator.buildReport(
            from: snapshots,
            timeframe: selectedTimeframe,
            focus: selectedFocus
        )
    }

    private var itemsByID: [UUID: ReturnItem] {
        Dictionary(
            items
                .filter { !$0.isDeleted && $0.modelContext != nil }
                .map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var nonZeroCategoryBuckets: [CategoryCount] {
        report.categoryBreakdown.filter { $0.units > 0 }
    }

    private var summaryExportFilename: String {
        CSVExporter.filename(prefix: "returns-summary")
    }

    var body: some View {
        NavigationStack {
            Group {
                if snapshots.isEmpty {
                    ContentUnavailableView(
                        "No Insights Yet",
                        systemImage: "chart.bar.xaxis",
                        description: Text("Log returns to see top returned items, condition trends, and category breakdowns.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemGroupedBackground))
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            controlsSection

                            if report.rankedItems.isEmpty {
                                filteredEmptyStateCard
                            } else {
                                kpiStrip
                                categorySplitCard
                                rankedItemsSection
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 24)
                    }
                    .background(Color(uiColor: .systemGroupedBackground))
                }
            }
            .navigationTitle("Insights")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    let rows = report.rankedItems
                    let filename = summaryExportFilename
                    ShareLink(
                        item: CSVExportFile(filename: filename) {
                            CSVExporter.exportSummaryCSV(rows: rows)
                        },
                        preview: SharePreview(filename)
                    ) {
                        Label("Export Summary CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(rows.isEmpty)
                    .accessibilityLabel("Export insights summary as CSV")
                }
            }
        }
    }

    // MARK: - Controls

    private var controlsSection: some View {
        VStack(spacing: 12) {
            Picker("Timeframe", selection: $selectedTimeframe) {
                ForEach(InsightsTimeframe.allCases) { timeframe in
                    Text(timeframe.displayName).tag(timeframe)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Insights timeframe")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(InsightsFocusFilter.allCases) { focus in
                        FilterChip(
                            title: focus.displayName,
                            systemImage: focusSymbol(for: focus),
                            isSelected: selectedFocus == focus,
                            tint: focusTint(for: focus)
                        ) {
                            selectedFocus = focus
                        }
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    // MARK: - KPI Strip

    private var kpiStrip: some View {
        HStack(spacing: 10) {
            kpiCard(
                title: "Total Units",
                value: report.totalUnits,
                systemImage: "cube.box.fill",
                tint: .accentColor
            )
            kpiCard(
                title: "Return Events",
                value: report.totalEvents,
                systemImage: "arrow.uturn.backward.circle.fill",
                tint: .orange
            )
            kpiCard(
                title: "Unique Items",
                value: report.uniqueItems,
                systemImage: "tag.fill",
                tint: .teal
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func kpiCard(
        title: String,
        value: Int,
        systemImage: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)

            Text("\(value)")
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.75)
                .lineLimit(1)

            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }

    // MARK: - Category Split Card

    private var categorySplitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Category Split")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(report.totalUnits) \(report.totalUnits == 1 ? "unit" : "units")")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Chart(nonZeroCategoryBuckets) { bucket in
                BarMark(
                    x: .value("Units", bucket.units)
                )
                .foregroundStyle(bucket.category.tintColor)
            }
            .chartXScale(domain: 0...max(report.totalUnits, 1))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .frame(height: 26)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel(categoryChartAccessibilityLabel)

            FlowWrapLayout(horizontalSpacing: 14, verticalSpacing: 8) {
                ForEach(nonZeroCategoryBuckets) { bucket in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(bucket.category.tintColor)
                            .frame(width: 9, height: 9)

                        Text(bucket.category.displayName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)

                        Text("\(bucket.units)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(bucket.category.displayName): \(bucket.units) \(bucket.units == 1 ? "unit" : "units")")
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Ranked Items

    private var rankedItemsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Most Returned Items")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(report.rankedItems.count) \(report.rankedItems.count == 1 ? "item" : "items")")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(report.rankedItems.enumerated()), id: \.element.id) { index, row in
                    if let targetItem = itemsByID[row.itemID],
                       !targetItem.isDeleted,
                       targetItem.modelContext != nil
                    {
                        NavigationLink {
                            ItemDetailView(
                                item: targetItem,
                                selectedTimeframe: selectedTimeframe
                            )
                        } label: {
                            rankedItemRowContent(
                                rank: index + 1,
                                row: row,
                                showsChevron: true
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        rankedItemRowContent(
                            rank: index + 1,
                            row: row,
                            showsChevron: false
                        )
                    }

                    if index < report.rankedItems.count - 1 {
                        Divider()
                            .padding(.leading, 46)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
        }
    }

    private func rankedItemRowContent(
        rank: Int,
        row: ItemFrequencyRow,
        showsChevron: Bool
    ) -> some View {
        let pills = breakdownPills(for: row)

        return HStack(alignment: .top, spacing: 10) {
            Text("#\(rank)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(rank <= 3 ? Color.accentColor : Color.secondary)
                .frame(minWidth: 28, alignment: .leading)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.primaryLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)

                        if let secondaryLabel = row.secondaryLabel {
                            Text(secondaryLabel)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(row.totalUnits) \(row.totalUnits == 1 ? "unit" : "units")")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)

                        Text("\(row.eventCount) \(row.eventCount == 1 ? "event" : "events")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if showsChevron {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 4)
                    }
                }

                if !pills.isEmpty {
                    FlowWrapLayout(horizontalSpacing: 6, verticalSpacing: 5) {
                        ForEach(pills) { pill in
                            Text(pill.text)
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(pill.tint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(pill.tint.opacity(0.13))
                                )
                        }
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Empty State

    private var filteredEmptyStateCard: some View {
        ContentUnavailableView {
            Label("No Matching Returns", systemImage: "chart.bar.xaxis")
        } description: {
            Text("No returns found for \(selectedTimeframe.displayName) under \"\(selectedFocus.displayName)\".")
        } actions: {
            if selectedTimeframe != .allTime || selectedFocus != .all {
                Button("Show All Returns") {
                    selectedTimeframe = .allTime
                    selectedFocus = .all
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Helpers

    private var categoryChartAccessibilityLabel: String {
        let parts = nonZeroCategoryBuckets.map { bucket in
            "\(bucket.category.displayName) \(bucket.units)"
        }
        return "Category split chart: \(parts.joined(separator: ", "))"
    }

    private func breakdownPills(for row: ItemFrequencyRow) -> [BreakdownPillItem] {
        var pills: [BreakdownPillItem] = []

        if row.newUnits > 0 {
            pills.append(
                BreakdownPillItem(
                    id: "cond-new",
                    text: "\(row.newUnits) \(ReturnCondition.new.shortName)",
                    tint: ReturnCondition.new.tintColor
                )
            )
        }
        if row.usedOrDefectiveUnits > 0 {
            pills.append(
                BreakdownPillItem(
                    id: "cond-used",
                    text: "\(row.usedOrDefectiveUnits) \(ReturnCondition.usedOrDefective.shortName)",
                    tint: ReturnCondition.usedOrDefective.tintColor
                )
            )
        }
        if row.dcUnits > 0 {
            pills.append(
                BreakdownPillItem(
                    id: "cat-dc",
                    text: "\(row.dcUnits) \(ReturnCategory.distributionCenter.shortName)",
                    tint: ReturnCategory.distributionCenter.tintColor
                )
            )
        }
        if row.storeUnits > 0 {
            pills.append(
                BreakdownPillItem(
                    id: "cat-store",
                    text: "\(row.storeUnits) \(ReturnCategory.keptInStore.shortName)",
                    tint: ReturnCategory.keptInStore.tintColor
                )
            )
        }
        if row.coreUnits > 0 {
            pills.append(
                BreakdownPillItem(
                    id: "cat-core",
                    text: "\(row.coreUnits) \(ReturnCategory.core.shortName)",
                    tint: ReturnCategory.core.tintColor
                )
            )
        }
        if row.warrantyUnits > 0 {
            pills.append(
                BreakdownPillItem(
                    id: "cat-warranty",
                    text: "\(row.warrantyUnits) \(ReturnCategory.warranty.shortName)",
                    tint: ReturnCategory.warranty.tintColor
                )
            )
        }

        return pills
    }

    private func focusSymbol(for focus: InsightsFocusFilter) -> String? {
        switch focus {
        case .all:
            return nil
        case .returnedAsNew:
            return ReturnCondition.new.symbolName
        case .warranties:
            return ReturnCategory.warranty.symbolName
        case .distributionCenter:
            return ReturnCategory.distributionCenter.symbolName
        case .keptInStore:
            return ReturnCategory.keptInStore.symbolName
        case .cores:
            return ReturnCategory.core.symbolName
        }
    }

    private func focusTint(for focus: InsightsFocusFilter) -> Color {
        switch focus {
        case .all:
            return .accentColor
        case .returnedAsNew:
            return ReturnCondition.new.tintColor
        case .warranties:
            return ReturnCategory.warranty.tintColor
        case .distributionCenter:
            return ReturnCategory.distributionCenter.tintColor
        case .keptInStore:
            return ReturnCategory.keptInStore.tintColor
        case .cores:
            return ReturnCategory.core.tintColor
        }
    }
}

private struct FlowWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else {
            return .zero
        }

        let maxWidth = proposal.width ?? .infinity
        let itemProposal = ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            if currentX > 0 && currentX + size.width > maxWidth {
                maxLineWidth = max(maxLineWidth, currentX - horizontalSpacing)
                currentX = 0
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }

            currentX += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
        }

        if currentX > 0 {
            maxLineWidth = max(maxLineWidth, currentX - horizontalSpacing)
        }

        let finalWidth = maxWidth.isFinite ? maxWidth : maxLineWidth
        return CGSize(width: finalWidth, height: currentY + lineHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let itemProposal = ProposedViewSize(width: bounds.width, height: nil)
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }

            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            currentX += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

#Preview("Insights") {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: ReturnItem.self, ReturnEntry.self, configurations: config)

    let itemA = ReturnItem(
        partNumber: "BP-4421",
        itemName: "Ceramic Brake Pads",
        normalizedKey: "PN:BP-4421"
    )
    let itemB = ReturnItem(
        partNumber: "ALT-902",
        itemName: "Remanufactured Alternator",
        normalizedKey: "PN:ALT-902"
    )
    container.mainContext.insert(itemA)
    container.mainContext.insert(itemB)

    let e1 = ReturnEntry(
        item: nil,
        quantity: 7,
        category: .warranty,
        condition: .usedOrDefective,
        returnedAt: .now,
        notes: "Noise complaint"
    )
    let e2 = ReturnEntry(
        item: nil,
        quantity: 5,
        category: .distributionCenter,
        condition: .new,
        returnedAt: Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now,
        notes: "Unopened box"
    )
    let e3 = ReturnEntry(
        item: nil,
        quantity: 4,
        category: .core,
        condition: .usedOrDefective,
        returnedAt: Calendar.current.date(byAdding: .day, value: -5, to: .now) ?? .now
    )
    container.mainContext.insert(e1)
    container.mainContext.insert(e2)
    container.mainContext.insert(e3)
    e1.item = itemA
    e2.item = itemA
    e3.item = itemB

    return InsightsView()
        .modelContainer(container)
}
