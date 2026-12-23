import Foundation
import SwiftData
import SwiftUI

struct HistoryView: View {
    private struct DayGroup: Identifiable {
        let dayStart: Date
        let entries: [ReturnEntry]
        let totalUnits: Int

        var id: Date { dayStart }
    }

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ReturnEntry.returnedAt, order: .reverse) private var entries: [ReturnEntry]

    @State private var searchText = ""
    @State private var selectedCategory: ReturnCategory?
    @State private var selectedCondition: HistoryConditionFilter = .all
    @State private var entryToEdit: ReturnEntry?
    @State private var errorMessage: String?

    private var activeEntries: [ReturnEntry] {
        entries.filter { entry in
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
    }

    private var trimmedSearchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasActiveFilters: Bool {
        !trimmedSearchQuery.isEmpty || selectedCategory != nil || selectedCondition != .all
    }

    private var filteredEntries: [ReturnEntry] {
        let query = trimmedSearchQuery

        return activeEntries.filter { entry in
            if let selectedCategory, entry.category != selectedCategory {
                return false
            }

            if !selectedCondition.matches(entry.condition) {
                return false
            }

            if !query.isEmpty {
                let liveItem = entry.item.flatMap { (!$0.isDeleted && $0.modelContext != nil) ? $0 : nil }
                let partNumber = liveItem?.partNumber ?? ""
                let itemName = liveItem?.itemName ?? ""
                let matchesQuery =
                    partNumber.localizedCaseInsensitiveContains(query)
                    || itemName.localizedCaseInsensitiveContains(query)
                    || entry.notes.localizedCaseInsensitiveContains(query)
                if !matchesQuery {
                    return false
                }
            }

            return true
        }
    }

    private var groupedEntries: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredEntries) { entry in
            calendar.startOfDay(for: entry.returnedAt)
        }

        return grouped.keys
            .sorted(by: >)
            .compactMap { dayStart in
                guard let dayEntries = grouped[dayStart], !dayEntries.isEmpty else {
                    return nil
                }
                let units = dayEntries.reduce(0) { $0 + $1.quantity }
                return DayGroup(dayStart: dayStart, entries: dayEntries, totalUnits: units)
            }
    }

    private var filteredSnapshots: [EntrySnapshot] {
        filteredEntries.compactMap(EntrySnapshot.init(entry:))
    }

    private var historyExportFilename: String {
        CSVExporter.filename(prefix: "returns-log")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !activeEntries.isEmpty {
                    filterBar
                    Divider()
                }

                contentArea
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("History")
            .searchable(text: $searchText, prompt: "Search part #, item, or notes")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    let snapshots = filteredSnapshots
                    let filename = historyExportFilename
                    ShareLink(
                        item: CSVExportFile(filename: filename) {
                            CSVExporter.exportHistoryCSV(snapshots: snapshots)
                        },
                        preview: SharePreview(filename)
                    ) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(snapshots.isEmpty)
                    .accessibilityLabel("Export filtered returns as CSV")
                }
            }
            .sheet(item: $entryToEdit) { entry in
                if !entry.isDeleted, entry.modelContext != nil {
                    EditReturnEntrySheet(entry: entry)
                }
            }
            .alert(
                "Unable to Delete Entry",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            errorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "An unexpected error occurred.")
            }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var contentArea: some View {
        if activeEntries.isEmpty {
            ContentUnavailableView(
                "No Returns Logged Yet",
                systemImage: "tray",
                description: Text("Logged returns will appear here grouped by day.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredEntries.isEmpty {
            ContentUnavailableView {
                Label("No Matching Returns", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("Try a different search term or clear your active filters.")
            } actions: {
                if hasActiveFilters {
                    Button("Clear Filters") {
                        clearFilters()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(groupedEntries) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            historyEntryRow(entry)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        deleteEntry(entry)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        daySectionHeader(for: group)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
        }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(
                        title: "All",
                        isSelected: selectedCategory == nil
                    ) {
                        selectedCategory = nil
                    }

                    ForEach(ReturnCategory.allCases) { category in
                        FilterChip(
                            title: category.shortName,
                            systemImage: category.symbolName,
                            isSelected: selectedCategory == category,
                            tint: category.tintColor
                        ) {
                            selectedCategory = (selectedCategory == category) ? nil : category
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HistoryConditionFilter.allCases) { filter in
                        FilterChip(
                            title: filter.displayName,
                            systemImage: conditionSymbol(for: filter),
                            isSelected: selectedCondition == filter,
                            tint: conditionTint(for: filter)
                        ) {
                            selectedCondition = filter
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 10)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func daySectionHeader(for group: DayGroup) -> some View {
        let dayTitle = formattedDayTitle(for: group.dayStart).uppercased()
        let unitLabel = group.totalUnits == 1 ? "unit" : "units"

        return HStack(spacing: 6) {
            Text(dayTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("·")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
            Text("\(group.totalUnits) \(unitLabel)")
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(formattedDayTitle(for: group.dayStart)), \(group.totalUnits) \(unitLabel)")
    }

    private func historyEntryRow(_ entry: ReturnEntry) -> some View {
        let liveItem = entry.item.flatMap { (!$0.isDeleted && $0.modelContext != nil) ? $0 : nil }
        let primaryLabel = liveItem?.primaryLabel ?? "Unnamed Item"
        let secondaryLabel = liveItem?.secondaryLabel
        let trimmedNotes = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            entryToEdit = entry
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(primaryLabel)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)

                        if let secondaryLabel {
                            Text(secondaryLabel)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    Text("×\(entry.quantity)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                        )
                }

                HStack(spacing: 6) {
                    CategoryBadge(category: entry.category, compact: true)
                    ConditionPill(condition: entry.condition, compact: true)

                    Spacer(minLength: 4)

                    Text(entry.returnedAt, format: .dateTime.hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !trimmedNotes.isEmpty {
                    Text(trimmedNotes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 1)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func formattedDayTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func conditionSymbol(for filter: HistoryConditionFilter) -> String? {
        switch filter {
        case .all:
            return nil
        case .new:
            return ReturnCondition.new.symbolName
        case .usedOrDefective:
            return ReturnCondition.usedOrDefective.symbolName
        }
    }

    private func conditionTint(for filter: HistoryConditionFilter) -> Color {
        switch filter {
        case .all:
            return .accentColor
        case .new:
            return ReturnCondition.new.tintColor
        case .usedOrDefective:
            return ReturnCondition.usedOrDefective.tintColor
        }
    }

    private func clearFilters() {
        searchText = ""
        selectedCategory = nil
        selectedCondition = .all
    }

    private func deleteEntry(_ entry: ReturnEntry) {
        guard !entry.isDeleted, entry.modelContext != nil else { return }
        do {
            try ReturnRepository.deleteEntry(entry, in: modelContext)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview("History") {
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

    let entry1 = ReturnEntry(
        item: nil,
        quantity: 2,
        category: .warranty,
        condition: .usedOrDefective,
        returnedAt: .now,
        notes: "Customer reported squealing after install"
    )
    let entry2 = ReturnEntry(
        item: nil,
        quantity: 1,
        category: .core,
        condition: .usedOrDefective,
        returnedAt: Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now,
        notes: "Core exchange returned in box"
    )
    container.mainContext.insert(entry1)
    container.mainContext.insert(entry2)
    entry1.item = itemA
    entry2.item = itemB

    return HistoryView()
        .modelContainer(container)
}
