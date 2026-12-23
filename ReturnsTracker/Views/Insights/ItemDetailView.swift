import Foundation
import SwiftData
import SwiftUI

struct ItemDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ReturnEntry.returnedAt, order: .reverse) private var allEntries: [ReturnEntry]

    let item: ReturnItem
    let selectedTimeframe: InsightsTimeframe

    @State private var isShowingEditItem = false
    @State private var shouldDismissAfterSheet = false
    @State private var entryToEdit: ReturnEntry?
    @State private var entryPendingDeletion: ReturnEntry?
    @State private var errorMessage: String?

    private let breakdownColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    private var itemEntries: [ReturnEntry] {
        guard !item.isDeleted else { return [] }
        let targetID = item.id
        return allEntries.filter { entry in
            !entry.isDeleted && entry.item?.isDeleted != true && entry.item?.id == targetID
        }
    }

    private var itemSnapshots: [EntrySnapshot] {
        itemEntries.compactMap(EntrySnapshot.init(entry:))
    }

    private var itemStats: (inTimeframe: ItemFrequencyRow?, allTime: ItemFrequencyRow?) {
        guard !item.isDeleted else { return (nil, nil) }
        return InsightsAggregator.buildItemStats(
            for: item.id,
            from: itemSnapshots,
            timeframe: selectedTimeframe
        )
    }

    var body: some View {
        Group {
            if item.isDeleted {
                EmptyView()
            } else {
                detailList
            }
        }
        .navigationTitle(item.isDeleted ? "Item Details" : item.primaryLabel)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit Item") {
                    isShowingEditItem = true
                }
                .disabled(item.isDeleted)
            }
        }
        .onChange(of: item.isDeleted) { _, isDeleted in
            if isDeleted && !isShowingEditItem && entryToEdit == nil {
                dismiss()
            }
        }
        .sheet(
            isPresented: $isShowingEditItem,
            onDismiss: {
                if shouldDismissAfterSheet || item.isDeleted {
                    dismiss()
                }
            }
        ) {
            if !item.isDeleted {
                EditItemSheet(item: item) {
                    shouldDismissAfterSheet = true
                }
            }
        }
        .sheet(
            item: $entryToEdit,
            onDismiss: {
                dismissIfItemDeletedOrEmpty()
            }
        ) { entry in
            EditReturnEntrySheet(entry: entry) {
                if item.isDeleted || itemEntries.isEmpty {
                    shouldDismissAfterSheet = true
                }
            }
        }
        .confirmationDialog(
            "Delete Return Entry?",
            isPresented: Binding(
                get: { entryPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        entryPendingDeletion = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: entryPendingDeletion
        ) { entry in
            Button("Delete Entry", role: .destructive) {
                deleteEntry(entry)
                entryPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                entryPendingDeletion = nil
            }
        } message: { entry in
            if itemEntries.count <= 1 {
                Text("This is the last return entry for this item. Deleting \(entry.quantity)× will also remove this item.")
            } else {
                Text("Remove this \(entry.quantity)× \(entry.category.displayName) return entry? This cannot be undone.")
            }
        }
        .alert(
            "Unable to Complete Action",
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

    // MARK: - Detail Content

    private var detailList: some View {
        let stats = itemStats

        return List {
            Section {
                itemHeaderCard
            }

            if selectedTimeframe != .allTime {
                Section(timeframeSectionTitle) {
                    breakdownCard(stats: stats.inTimeframe)
                }
            }

            Section("All-Time Breakdown") {
                breakdownCard(stats: stats.allTime)
            }

            Section {
                if itemEntries.isEmpty {
                    Text("No return entries recorded for this item.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(itemEntries) { entry in
                        entryRow(entry)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    entryPendingDeletion = entry
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            } header: {
                Text("Return Entries (\(itemEntries.count))")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var itemHeaderCard: some View {
        let cleanedPartNumber = ItemKeyNormalizer.cleanWhitespace(item.partNumber)
        let cleanedItemName = ItemKeyNormalizer.cleanWhitespace(item.itemName)

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.primaryLabel)
                    .font(
                        cleanedItemName.isEmpty && !cleanedPartNumber.isEmpty
                            ? Font.title3.weight(.bold).monospaced()
                            : Font.title3.weight(.bold)
                    )
                    .foregroundStyle(.primary)

                HStack(spacing: 6) {
                    Text("Part #")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if cleanedPartNumber.isEmpty {
                        Text("Not set")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        Text(cleanedPartNumber)
                            .font(.subheadline.weight(.semibold).monospaced())
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                            )
                    }
                }

                if cleanedItemName.isEmpty {
                    HStack(spacing: 6) {
                        Text("Item Name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("Not set")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if let mostRecent = itemEntries.first?.returnedAt {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Last returned \(mostRecent.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func breakdownCard(stats: ItemFrequencyRow?) -> some View {
        let totalUnits = stats?.totalUnits ?? 0
        let eventCount = stats?.eventCount ?? 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(totalUnits) \(totalUnits == 1 ? "unit" : "units")")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(eventCount) \(eventCount == 1 ? "event" : "events")")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: breakdownColumns, spacing: 8) {
                ForEach(ReturnCategory.allCases) { category in
                    breakdownMetricTile(
                        title: category.displayName,
                        units: units(for: category, in: stats),
                        systemImage: category.symbolName,
                        tint: category.tintColor
                    )
                }
            }

            Divider()

            LazyVGrid(columns: breakdownColumns, spacing: 8) {
                ForEach(ReturnCondition.allCases) { condition in
                    breakdownMetricTile(
                        title: condition.displayName,
                        units: units(for: condition, in: stats),
                        systemImage: condition.symbolName,
                        tint: condition.tintColor
                    )
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func breakdownMetricTile(
        title: String,
        units: Int,
        systemImage: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(units > 0 ? tint : Color.secondary)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Text("\(units)")
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(units > 0 ? Color(uiColor: .label) : Color(uiColor: .tertiaryLabel))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    units > 0
                        ? tint.opacity(0.10)
                        : Color(uiColor: .tertiarySystemGroupedBackground)
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(units) \(units == 1 ? "unit" : "units")")
    }

    private func entryRow(_ entry: ReturnEntry) -> some View {
        let trimmedNotes = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            entryToEdit = entry
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    Text(entry.returnedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.primary)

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
                    Spacer(minLength: 0)
                }

                if !trimmedNotes.isEmpty {
                    Text(trimmedNotes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .padding(.top, 1)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private var timeframeSectionTitle: String {
        switch selectedTimeframe {
        case .sevenDays:
            return "Last 7 Days"
        case .thirtyDays:
            return "Last 30 Days"
        case .ninetyDays:
            return "Last 90 Days"
        case .allTime:
            return "All-Time Breakdown"
        }
    }

    private func units(for category: ReturnCategory, in stats: ItemFrequencyRow?) -> Int {
        guard let stats else { return 0 }
        switch category {
        case .distributionCenter:
            return stats.dcUnits
        case .keptInStore:
            return stats.storeUnits
        case .core:
            return stats.coreUnits
        case .warranty:
            return stats.warrantyUnits
        }
    }

    private func units(for condition: ReturnCondition, in stats: ItemFrequencyRow?) -> Int {
        guard let stats else { return 0 }
        switch condition {
        case .new:
            return stats.newUnits
        case .usedOrDefective:
            return stats.usedOrDefectiveUnits
        }
    }

    private func deleteEntry(_ entry: ReturnEntry) {
        guard !entry.isDeleted else {
            dismissIfItemDeletedOrEmpty()
            return
        }

        let wasLastEntry = itemEntries.count <= 1
        do {
            try ReturnRepository.deleteEntry(entry, in: modelContext)
            if wasLastEntry || item.isDeleted || itemEntries.isEmpty {
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func dismissIfItemDeletedOrEmpty() {
        if shouldDismissAfterSheet || item.isDeleted || itemEntries.isEmpty {
            dismiss()
        }
    }
}

// MARK: - Edit Item Sheet

private struct EditItemSheet: View {
    private enum Field: Hashable {
        case partNumber
        case itemName
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let item: ReturnItem
    let onMerged: () -> Void

    @State private var partNumber: String
    @State private var itemName: String
    @State private var isShowingMergeConfirmation = false
    @State private var pendingMergeTargetLabel = ""
    @State private var errorMessage: String?

    @FocusState private var focusedField: Field?

    init(item: ReturnItem, onMerged: @escaping () -> Void) {
        self.item = item
        self.onMerged = onMerged
        _partNumber = State(initialValue: item.partNumber)
        _itemName = State(initialValue: item.itemName)
    }

    private var canSave: Bool {
        ItemKeyNormalizer.makeKey(partNumber: partNumber, itemName: itemName) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Part Number", text: $partNumber)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .partNumber)

                    TextField("Item Name", text: $itemName)
                        .focused($focusedField, equals: .itemName)
                } header: {
                    Text("Canonical Item Details")
                } footer: {
                    Text("Enter a part number, item name, or both. Updating this item applies to all of its return entries. If it matches an existing item, you will be asked before merging.")
                }
            }
            .navigationTitle("Edit Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        attemptSave()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
            }
            .alert(
                "Merge with \(pendingMergeTargetLabel)?",
                isPresented: $isShowingMergeConfirmation
            ) {
                Button("Merge Items", role: .destructive) {
                    confirmMerge()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All return entries from this item will be combined under \(pendingMergeTargetLabel), and the duplicate item will be removed.")
            }
            .alert(
                "Unable to Save Item",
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

    private func attemptSave() {
        do {
            let collision = try ReturnRepository.checkItemUpdateCollision(
                for: item,
                newPartNumber: partNumber,
                newItemName: itemName,
                in: modelContext
            )

            switch collision {
            case .none:
                try ReturnRepository.updateOrMergeItem(
                    item,
                    newPartNumber: partNumber,
                    newItemName: itemName,
                    in: modelContext
                )
                dismiss()

            case .willMerge(into: let existing):
                pendingMergeTargetLabel = existing.compactLabel
                isShowingMergeConfirmation = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func confirmMerge() {
        do {
            try ReturnRepository.updateOrMergeItem(
                item,
                newPartNumber: partNumber,
                newItemName: itemName,
                in: modelContext
            )
            onMerged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview("Item Detail") {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: ReturnItem.self, ReturnEntry.self, configurations: config)

    let item = ReturnItem(
        partNumber: "BP-4421",
        itemName: "Ceramic Brake Pads",
        normalizedKey: "PN:BP-4421"
    )
    container.mainContext.insert(item)

    let e1 = ReturnEntry(
        item: nil,
        quantity: 2,
        category: .warranty,
        condition: .usedOrDefective,
        returnedAt: .now,
        notes: "Squealing after 2 weeks"
    )
    let e2 = ReturnEntry(
        item: nil,
        quantity: 3,
        category: .distributionCenter,
        condition: .new,
        returnedAt: Calendar.current.date(byAdding: .day, value: -14, to: .now) ?? .now,
        notes: "Wrong vehicle fitment, unopened"
    )
    let e3 = ReturnEntry(
        item: nil,
        quantity: 1,
        category: .keptInStore,
        condition: .new,
        returnedAt: Calendar.current.date(byAdding: .day, value: -45, to: .now) ?? .now
    )
    container.mainContext.insert(e1)
    container.mainContext.insert(e2)
    container.mainContext.insert(e3)
    e1.item = item
    e2.item = item
    e3.item = item

    return NavigationStack {
        ItemDetailView(item: item, selectedTimeframe: .thirtyDays)
    }
    .modelContainer(container)
}
