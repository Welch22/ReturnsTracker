import Foundation
import SwiftData
import SwiftUI

struct ItemDetailView: View {
    private struct EditItemSheetPayload: Identifiable {
        let id: UUID
        let initialPartNumber: String
        let initialItemName: String
    }

    private struct DeleteEntryConfirmation: Identifiable {
        let id: UUID
        let quantity: Int
        let categoryDisplayName: String
        let isLastEntry: Bool
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allItems: [ReturnItem]
    @Query(sort: \ReturnEntry.returnedAt, order: .reverse) private var allEntries: [ReturnEntry]

    private let itemID: UUID
    let selectedTimeframe: InsightsTimeframe

    @State private var editItemPayload: EditItemSheetPayload?
    @State private var entryToEdit: ReturnEntry?
    @State private var entryPendingDeletion: DeleteEntryConfirmation?
    @State private var shouldDismissAfterSheet = false
    @State private var isDismissing = false
    @State private var lastKnownTitle: String
    @State private var errorMessage: String?

    private let breakdownColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    init(item: ReturnItem, selectedTimeframe: InsightsTimeframe) {
        self.itemID = item.id
        self.selectedTimeframe = selectedTimeframe
        _lastKnownTitle = State(initialValue: item.primaryLabel)
    }

    private var liveItem: ReturnItem? {
        guard !isDismissing else { return nil }
        return allItems.first { !$0.isDeleted && $0.modelContext != nil && $0.id == itemID }
    }

    private var itemEntries: [ReturnEntry] {
        guard !isDismissing, liveItem != nil else { return [] }
        return allEntries.filter { entry in
            guard !entry.isDeleted,
                  entry.modelContext != nil,
                  let parent = entry.item,
                  !parent.isDeleted,
                  parent.modelContext != nil
            else {
                return false
            }
            return parent.id == itemID
        }
    }

    private var itemSnapshots: [EntrySnapshot] {
        itemEntries.compactMap(EntrySnapshot.init(entry:))
    }

    private var itemStats: (inTimeframe: ItemFrequencyRow?, allTime: ItemFrequencyRow?) {
        guard !isDismissing, liveItem != nil else { return (nil, nil) }
        return InsightsAggregator.buildItemStats(
            for: itemID,
            from: itemSnapshots,
            timeframe: selectedTimeframe
        )
    }

    var body: some View {
        Group {
            if !isDismissing, let currentItem = liveItem {
                detailList(for: currentItem)
            } else {
                EmptyView()
            }
        }
        .navigationTitle(isDismissing ? lastKnownTitle : (liveItem?.primaryLabel ?? lastKnownTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit Item") {
                    if !isDismissing, let currentItem = liveItem {
                        editItemPayload = EditItemSheetPayload(
                            id: currentItem.id,
                            initialPartNumber: currentItem.partNumber,
                            initialItemName: currentItem.itemName
                        )
                    }
                }
                .disabled(isDismissing || liveItem == nil)
            }
        }
        .onAppear {
            if !isDismissing && liveItem == nil {
                triggerDismiss()
            }
        }
        .onChange(of: isDismissing ? nil : liveItem?.primaryLabel) { _, newTitle in
            if let newTitle {
                lastKnownTitle = newTitle
            }
        }
        .onChange(of: isDismissing ? true : (liveItem == nil)) { _, isMissing in
            if !isDismissing && isMissing && editItemPayload == nil && entryToEdit == nil {
                triggerDismiss()
            }
        }
        .sheet(
            item: $editItemPayload,
            onDismiss: {
                dismissIfItemGoneOrEmpty()
            }
        ) { payload in
            EditItemSheet(
                itemID: payload.id,
                initialPartNumber: payload.initialPartNumber,
                initialItemName: payload.initialItemName
            ) {
                shouldDismissAfterSheet = true
            }
        }
        .sheet(
            item: $entryToEdit,
            onDismiss: {
                dismissIfItemGoneOrEmpty()
            }
        ) { entry in
            EditReturnEntrySheet(entry: entry) {
                if liveItem == nil || itemEntries.isEmpty {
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
        ) { pending in
            Button("Delete Entry", role: .destructive) {
                entryPendingDeletion = nil
                deleteEntry(withID: pending.id)
            }
            Button("Cancel", role: .cancel) {
                entryPendingDeletion = nil
            }
        } message: { pending in
            if pending.isLastEntry {
                Text("This is the last return entry for this item. Deleting \(pending.quantity)× will also remove this item.")
            } else {
                Text("Remove this \(pending.quantity)× \(pending.categoryDisplayName) return entry? This cannot be undone.")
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

    private func detailList(for currentItem: ReturnItem) -> some View {
        let stats = itemStats
        let entries = itemEntries

        return List {
            Section {
                itemHeaderCard(for: currentItem, mostRecentDate: entries.first?.returnedAt)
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
                if entries.isEmpty {
                    Text("No return entries recorded for this item.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(entries) { entry in
                        entryRow(entry)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    entryPendingDeletion = DeleteEntryConfirmation(
                                        id: entry.id,
                                        quantity: entry.quantity,
                                        categoryDisplayName: entry.category.displayName,
                                        isLastEntry: entries.count <= 1
                                    )
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            } header: {
                Text("Return Entries (\(entries.count))")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func itemHeaderCard(for currentItem: ReturnItem, mostRecentDate: Date?) -> some View {
        let cleanedPartNumber = ItemKeyNormalizer.cleanWhitespace(currentItem.partNumber)
        let cleanedItemName = ItemKeyNormalizer.cleanWhitespace(currentItem.itemName)

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(currentItem.primaryLabel)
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

            if let mostRecentDate {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Last returned \(mostRecentDate.formatted(date: .abbreviated, time: .shortened))")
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
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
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

    private func deleteEntry(withID entryID: UUID) {
        guard !isDismissing else { return }
        guard let entry = itemEntries.first(where: { !$0.isDeleted && $0.modelContext != nil && $0.id == entryID })
        else {
            dismissIfItemGoneOrEmpty()
            return
        }

        let wasLastEntry = itemEntries.count <= 1
        do {
            try ReturnRepository.deleteEntry(entry, in: modelContext)
            if wasLastEntry || liveItem == nil || itemEntries.isEmpty {
                triggerDismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func dismissIfItemGoneOrEmpty() {
        guard !isDismissing else { return }
        if shouldDismissAfterSheet || liveItem == nil || itemEntries.isEmpty {
            triggerDismiss()
        }
    }

    private func triggerDismiss() {
        guard !isDismissing else { return }
        isDismissing = true
        dismiss()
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

    let itemID: UUID
    let onMerged: () -> Void

    @State private var partNumber: String
    @State private var itemName: String
    @State private var isShowingMergeConfirmation = false
    @State private var pendingMergeTargetLabel = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    @FocusState private var focusedField: Field?

    init(
        itemID: UUID,
        initialPartNumber: String,
        initialItemName: String,
        onMerged: @escaping () -> Void
    ) {
        self.itemID = itemID
        self.onMerged = onMerged
        _partNumber = State(initialValue: initialPartNumber)
        _itemName = State(initialValue: initialItemName)
    }

    private var canSave: Bool {
        !isSubmitting
            && ItemKeyNormalizer.makeKey(partNumber: partNumber, itemName: itemName) != nil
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

    private func resolveLiveItem() throws -> ReturnItem {
        let targetID = itemID
        let descriptor = FetchDescriptor<ReturnItem>(
            predicate: #Predicate<ReturnItem> { candidate in
                candidate.id == targetID
            }
        )
        guard let live = try modelContext.fetch(descriptor).first,
              !live.isDeleted,
              live.modelContext != nil
        else {
            throw ReturnRepositoryError.itemNotFound
        }
        return live
    }

    private func attemptSave() {
        guard !isSubmitting else { return }
        do {
            let liveItem = try resolveLiveItem()
            let collision = try ReturnRepository.checkItemUpdateCollision(
                for: liveItem,
                newPartNumber: partNumber,
                newItemName: itemName,
                in: modelContext
            )

            switch collision {
            case .none:
                isSubmitting = true
                try ReturnRepository.updateOrMergeItem(
                    liveItem,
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
            isSubmitting = false
            errorMessage = error.localizedDescription
        }
    }

    private func confirmMerge() {
        guard !isSubmitting else { return }
        isSubmitting = true
        do {
            let liveItem = try resolveLiveItem()
            try ReturnRepository.updateOrMergeItem(
                liveItem,
                newPartNumber: partNumber,
                newItemName: itemName,
                in: modelContext
            )
            onMerged()
            dismiss()
        } catch {
            isSubmitting = false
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
