import SwiftData
import SwiftUI
import UIKit

struct LogFormDraft: Equatable {
    static let maxQuantity = 9_999

    var partNumber: String {
        didSet {
            reconcileSelectedItemAfterTextEdit()
        }
    }
    var itemName: String {
        didSet {
            reconcileSelectedItemAfterTextEdit()
        }
    }
    var selectedItemID: UUID?
    var quantity: Int
    var category: ReturnCategory
    var condition: ReturnCondition
    var didManuallyOverrideCondition: Bool
    var returnedAt: Date
    var notes: String

    private var selectedNormalizedPartNumber: String?
    private var selectedNormalizedItemName: String?

    init(
        partNumber: String = "",
        itemName: String = "",
        selectedItemID: UUID? = nil,
        quantity: Int = 1,
        category: ReturnCategory = .distributionCenter,
        condition: ReturnCondition? = nil,
        didManuallyOverrideCondition: Bool = false,
        returnedAt: Date = Date(),
        notes: String = ""
    ) {
        self.partNumber = partNumber
        self.itemName = itemName
        self.selectedItemID = selectedItemID
        self.quantity = quantity
        self.category = category
        self.condition = condition ?? category.defaultCondition
        self.didManuallyOverrideCondition = didManuallyOverrideCondition
        self.returnedAt = returnedAt
        self.notes = notes
        if selectedItemID != nil {
            self.selectedNormalizedPartNumber = ItemKeyNormalizer.normalizedPartNumber(partNumber)
            self.selectedNormalizedItemName = ItemKeyNormalizer.cleanWhitespace(itemName).lowercased()
        } else {
            self.selectedNormalizedPartNumber = nil
            self.selectedNormalizedItemName = nil
        }
    }

    var canSubmit: Bool {
        ItemKeyNormalizer.makeKey(partNumber: partNumber, itemName: itemName) != nil
            && quantity >= 1
    }

    var toastLabel: String {
        let normalizedPart = ItemKeyNormalizer.normalizedPartNumber(partNumber)
        if !normalizedPart.isEmpty {
            return normalizedPart
        }

        let cleanedName = ItemKeyNormalizer.cleanWhitespace(itemName)
        if !cleanedName.isEmpty {
            return cleanedName
        }

        return "Item"
    }

    mutating func selectCategory(_ newCategory: ReturnCategory) {
        category = newCategory
        if !didManuallyOverrideCondition {
            condition = newCategory.defaultCondition
        }
    }

    mutating func selectCondition(_ newCondition: ReturnCondition) {
        condition = newCondition
        didManuallyOverrideCondition = true
    }

    mutating func applySuggestion(_ candidate: ItemSuggestionCandidate) {
        clearSelectedItem()
        partNumber = candidate.partNumber
        itemName = candidate.itemName
        selectedItemID = candidate.id
        selectedNormalizedPartNumber = ItemKeyNormalizer.normalizedPartNumber(candidate.partNumber)
        selectedNormalizedItemName = ItemKeyNormalizer.cleanWhitespace(candidate.itemName).lowercased()
    }

    mutating func clearSelectedItem() {
        selectedItemID = nil
        selectedNormalizedPartNumber = nil
        selectedNormalizedItemName = nil
    }

    mutating func incrementQuantity() {
        quantity = min(max(1, quantity) + 1, Self.maxQuantity)
    }

    mutating func decrementQuantity() {
        quantity = max(1, quantity - 1)
    }

    mutating func setQuantity(_ newValue: Int) {
        quantity = min(max(1, newValue), Self.maxQuantity)
    }

    /// Resets item fields, quantity, timestamp, notes, and manual condition override.
    /// Preserves the active `category` for fast sequential logging in the same bucket
    /// while restoring `condition` to `category.defaultCondition`.
    mutating func reset() {
        clearSelectedItem()
        partNumber = ""
        itemName = ""
        quantity = 1
        returnedAt = Date()
        notes = ""
        didManuallyOverrideCondition = false
        condition = category.defaultCondition
    }

    private mutating func reconcileSelectedItemAfterTextEdit() {
        guard selectedItemID != nil else { return }

        if ItemKeyNormalizer.makeKey(partNumber: partNumber, itemName: itemName) == nil {
            clearSelectedItem()
            return
        }

        let currentPart = ItemKeyNormalizer.normalizedPartNumber(partNumber)
        let currentName = ItemKeyNormalizer.cleanWhitespace(itemName).lowercased()

        if let originalPart = selectedNormalizedPartNumber, !originalPart.isEmpty {
            if currentPart != originalPart {
                clearSelectedItem()
            }
        } else if let originalName = selectedNormalizedItemName, !originalName.isEmpty {
            if currentName != originalName {
                clearSelectedItem()
            }
        }
    }

    static func == (lhs: LogFormDraft, rhs: LogFormDraft) -> Bool {
        lhs.partNumber == rhs.partNumber
            && lhs.itemName == rhs.itemName
            && lhs.selectedItemID == rhs.selectedItemID
            && lhs.quantity == rhs.quantity
            && lhs.category == rhs.category
            && lhs.condition == rhs.condition
            && lhs.didManuallyOverrideCondition == rhs.didManuallyOverrideCondition
            && lhs.returnedAt == rhs.returnedAt
            && lhs.notes == rhs.notes
    }
}

struct LogReturnView: View {
    private enum FormField: Hashable {
        case partNumber
        case itemName
        case quantity
        case notes
    }

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ReturnItem.createdAt, order: .reverse) private var allItems: [ReturnItem]
    @Query(sort: \ReturnEntry.returnedAt, order: .reverse) private var allEntries: [ReturnEntry]

    @State private var draft = LogFormDraft()
    @State private var quantityText = "1"
    @State private var isOptionalSectionExpanded = false
    @State private var didCustomizeDate = false
    @State private var toastMessage: String?
    @State private var toastDismissTask: Task<Void, Never>?
    @State private var entryToEdit: ReturnEntry?
    @State private var entryPendingDeletion: ReturnEntry?
    @State private var errorMessage: String?

    @FocusState private var focusedField: FormField?

    private let categoryColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    private var resolvedQuantity: Int? {
        let digitsOnly = quantityText.filter(\.isNumber)
        guard let parsed = Int(digitsOnly), parsed >= 1 else {
            return nil
        }
        return min(parsed, LogFormDraft.maxQuantity)
    }

    private var canSubmitForm: Bool {
        draft.canSubmit && resolvedQuantity != nil
    }

    private var activeItems: [ReturnItem] {
        allItems.filter { !$0.isDeleted && $0.modelContext != nil }
    }

    private var activeEntries: [ReturnEntry] {
        allEntries.filter { entry in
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

    private var suggestionCandidates: [ItemSuggestionCandidate] {
        activeItems.map { item in
            let activeEntryCount = item.entries.filter {
                !$0.isDeleted && $0.modelContext != nil
            }.count
            return ItemSuggestionCandidate(
                id: item.id,
                partNumber: item.partNumber,
                itemName: item.itemName,
                entryCount: activeEntryCount
            )
        }
    }

    private var activeSuggestionQuery: String {
        switch focusedField {
        case .partNumber:
            return draft.partNumber
        case .itemName:
            return draft.itemName
        case .quantity, .notes, .none:
            return ""
        }
    }

    private var suggestions: [ItemSuggestionCandidate] {
        let query = ItemKeyNormalizer.cleanWhitespace(activeSuggestionQuery)
        guard !query.isEmpty else { return [] }

        let ranked = ItemKeyNormalizer.rankSuggestions(
            query: query,
            candidates: suggestionCandidates,
            limit: 5
        )

        if let selectedID = draft.selectedItemID {
            return ranked.filter { $0.id != selectedID }
        }
        return ranked
    }

    private var todayEntries: [ReturnEntry] {
        let calendar = Calendar.current
        return activeEntries.filter { calendar.isDateInToday($0.returnedAt) }
    }

    private var todayTotalUnits: Int {
        todayEntries.reduce(0) { $0 + $1.quantity }
    }

    private var recentTodayEntries: [ReturnEntry] {
        Array(todayEntries.prefix(3))
    }

    private var conditionBinding: Binding<ReturnCondition> {
        Binding(
            get: { draft.condition },
            set: { newCondition in
                draft.selectCondition(newCondition)
            }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    itemIdentificationCard
                    quantityCard
                    categorySection
                    conditionCard
                    optionalDetailsCard
                    submitButton
                    todayReturnsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Log Return")
            .overlay(alignment: .top) {
                if let toastMessage {
                    ConfirmationToast(message: toastMessage)
                        .padding(.top, 8)
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: toastMessage)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
            }
            .sheet(item: $entryToEdit) { entry in
                if !entry.isDeleted, entry.modelContext != nil {
                    EditReturnEntrySheet(entry: entry)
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
                if !entry.isDeleted, entry.modelContext != nil {
                    let itemLabel: String = {
                        if let item = entry.item, !item.isDeleted, item.modelContext != nil {
                            return item.primaryLabel
                        }
                        return "this item"
                    }()
                    Text("Remove \(entry.quantity)× \(itemLabel)? This cannot be undone.")
                } else {
                    Text("Remove this return entry? This cannot be undone.")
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
            .onChange(of: quantityText) { _, newValue in
                let filtered = newValue.filter(\.isNumber)
                if filtered != newValue {
                    quantityText = filtered
                    return
                }
                if filtered.count > 5 {
                    draft.setQuantity(LogFormDraft.maxQuantity)
                    quantityText = String(LogFormDraft.maxQuantity)
                    return
                }
                guard let parsed = Int(filtered) else { return }
                let clamped = min(max(1, parsed), LogFormDraft.maxQuantity)
                draft.setQuantity(clamped)
                if clamped != parsed {
                    quantityText = String(clamped)
                }
            }
            .onChange(of: focusedField) { _, newFocus in
                if newFocus != .quantity && resolvedQuantity == nil {
                    quantityText = String(max(1, draft.quantity))
                }
            }
            .onChange(of: isOptionalSectionExpanded) { _, isExpanded in
                if isExpanded && !didCustomizeDate {
                    draft.returnedAt = Date()
                }
            }
            .onDisappear {
                toastDismissTask?.cancel()
            }
        }
    }

    // MARK: - Form Sections

    private var itemIdentificationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Part Number")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if draft.selectedItemID != nil {
                        matchedItemPill
                    }
                }

                HStack(spacing: 8) {
                    TextField("e.g. BP-4421", text: $draft.partNumber)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: .partNumber)
                        .onSubmit {
                            focusedField = .itemName
                        }
                    if !draft.partNumber.isEmpty {
                        Button {
                            draft.partNumber = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear part number")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                )
            }

            if !suggestions.isEmpty {
                suggestionsRow
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Item Name (optional if part # given)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    TextField("e.g. Ceramic Brake Pads", text: $draft.itemName)
                        .submitLabel(.done)
                        .focused($focusedField, equals: .itemName)
                        .onSubmit {
                            focusedField = nil
                        }
                    if !draft.itemName.isEmpty {
                        Button {
                            draft.itemName = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear item name")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                )
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private var matchedItemPill: some View {
        HStack(spacing: 4) {
            Image(systemName: "link")
                .font(.caption2.weight(.semibold))
            Text("Matched item")
                .font(.caption.weight(.medium))
            Button {
                draft.clearSelectedItem()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Unlink matched item")
        }
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(Color.accentColor.opacity(0.12))
        )
    }

    private var suggestionsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Suggestions")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions) { candidate in
                        Button {
                            draft.applySuggestion(candidate)
                            focusedField = nil
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(suggestionLabel(for: candidate))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.12))
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    private var quantityCard: some View {
        HStack(spacing: 12) {
            Text("Quantity")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer()

            HStack(spacing: 8) {
                Button {
                    draft.decrementQuantity()
                    quantityText = String(draft.quantity)
                } label: {
                    Image(systemName: "minus")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(draft.quantity <= 1)
                .opacity(draft.quantity <= 1 ? 0.4 : 1.0)
                .accessibilityLabel("Decrease quantity")

                TextField("1", text: $quantityText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.headline.monospacedDigit())
                    .frame(width: 58, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    )
                    .focused($focusedField, equals: .quantity)
                    .accessibilityLabel("Quantity")

                Button {
                    draft.incrementQuantity()
                    quantityText = String(draft.quantity)
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Increase quantity")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Return Type")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            LazyVGrid(columns: categoryColumns, spacing: 10) {
                ForEach(ReturnCategory.allCases) { category in
                    categoryCard(for: category)
                }
            }
        }
    }

    private func categoryCard(for category: ReturnCategory) -> some View {
        let isSelected = draft.category == category
        return Button {
            withAnimation(.snappy(duration: 0.18)) {
                draft.selectCategory(category)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: category.symbolName)
                        .font(.title3)
                        .foregroundStyle(category.tintColor)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(category.tintColor)
                    }
                }

                Text(category.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        isSelected
                            ? category.tintColor.opacity(0.14)
                            : Color(uiColor: .secondarySystemGroupedBackground)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected ? category.tintColor : Color(uiColor: .separator).opacity(0.35),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var conditionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Condition")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(draft.didManuallyOverrideCondition ? "Manual" : "Auto")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Picker("Condition", selection: conditionBinding) {
                ForEach(ReturnCondition.allCases) { condition in
                    Text(condition.displayName).tag(condition)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private var optionalDetailsCard: some View {
        DisclosureGroup(isExpanded: $isOptionalSectionExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                DatePicker(
                    "Return Date",
                    selection: Binding(
                        get: { draft.returnedAt },
                        set: { newDate in
                            draft.returnedAt = newDate
                            didCustomizeDate = true
                        }
                    ),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .font(.subheadline)
                .padding(.top, 8)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField(
                        "Reason, defect, or reference…",
                        text: $draft.notes,
                        axis: .vertical
                    )
                    .font(.body)
                    .lineLimit(2...5)
                    .focused($focusedField, equals: .notes)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    )
                }
            }
        } label: {
            Text("Date & Notes (optional)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private var submitButton: some View {
        Button(action: submitReturn) {
            Label("Log Return", systemImage: "plus.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!canSubmitForm)
    }

    private var todayReturnsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today's Returns")
                    .font(.headline)
                Spacer()
                Text("\(todayTotalUnits) \(todayTotalUnits == 1 ? "unit" : "units") logged")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if recentTodayEntries.isEmpty {
                Text("No returns logged yet today.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recentTodayEntries.enumerated()), id: \.element.id) { index, entry in
                        todayEntryRow(entry)
                        if index < recentTodayEntries.count - 1 {
                            Divider()
                                .padding(.vertical, 8)
                        }
                    }
                }

                if todayEntries.count > recentTodayEntries.count {
                    Text("Showing 3 most recent of \(todayEntries.count) logged today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private func todayEntryRow(_ entry: ReturnEntry) -> some View {
        let liveItem: ReturnItem? = {
            guard !entry.isDeleted,
                  entry.modelContext != nil,
                  let item = entry.item,
                  !item.isDeleted,
                  item.modelContext != nil
            else {
                return nil
            }
            return item
        }()
        let compactLabel = liveItem?.compactLabel ?? "Unnamed Item"
        let primaryLabel = liveItem?.primaryLabel ?? "return entry"

        return HStack(alignment: .center, spacing: 10) {
            Button {
                entryToEdit = entry
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(compactLabel)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("×\(entry.quantity)")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.primary)
                    }

                    HStack(spacing: 6) {
                        CategoryBadge(category: entry.category, compact: true)
                        ConditionPill(condition: entry.condition, compact: true)
                        Spacer(minLength: 4)
                        Text(entry.returnedAt.formatted(date: .omitted, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                entryPendingDeletion = entry
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(primaryLabel)")
        }
        .contextMenu {
            Button {
                entryToEdit = entry
            } label: {
                Label("Edit", systemImage: "pencil")
            }

            Button(role: .destructive) {
                entryPendingDeletion = entry
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Helpers & Actions

    private func suggestionLabel(for candidate: ItemSuggestionCandidate) -> String {
        let cleanedPart = ItemKeyNormalizer.cleanWhitespace(candidate.partNumber)
        let cleanedName = ItemKeyNormalizer.cleanWhitespace(candidate.itemName)
        switch (cleanedPart.isEmpty, cleanedName.isEmpty) {
        case (false, false):
            return "\(cleanedPart) · \(cleanedName)"
        case (false, true):
            return cleanedPart
        case (true, false):
            return cleanedName
        case (true, true):
            return "Unnamed Item"
        }
    }

    private func submitReturn() {
        guard let finalQuantity = resolvedQuantity else { return }
        draft.setQuantity(finalQuantity)
        let selectedItem = draft.selectedItemID.flatMap { selectedID in
            activeItems.first { $0.id == selectedID }
        }
        let loggedCategory = draft.category
        let fallbackLabel = draft.toastLabel
        let effectiveReturnedAt = didCustomizeDate ? draft.returnedAt : Date()

        do {
            let entry = try ReturnRepository.logReturn(
                in: modelContext,
                partNumber: draft.partNumber,
                itemName: draft.itemName,
                selectedItem: selectedItem,
                quantity: finalQuantity,
                category: draft.category,
                condition: draft.condition,
                returnedAt: effectiveReturnedAt,
                notes: draft.notes
            )

            let resolvedLabel: String
            if !entry.isDeleted,
               entry.modelContext != nil,
               let item = entry.item,
               !item.isDeleted,
               item.modelContext != nil
            {
                let normalizedPart = ItemKeyNormalizer.normalizedPartNumber(item.partNumber)
                resolvedLabel = normalizedPart.isEmpty ? item.primaryLabel : normalizedPart
            } else {
                resolvedLabel = fallbackLabel
            }

            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)

            showToast("Logged \(finalQuantity)× \(resolvedLabel) • \(loggedCategory.shortName)")

            draft.reset()
            quantityText = "1"
            focusedField = nil
            isOptionalSectionExpanded = false
            didCustomizeDate = false
        } catch {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.error)
            errorMessage = error.localizedDescription
        }
    }

    private func deleteEntry(_ entry: ReturnEntry) {
        guard !entry.isDeleted, entry.modelContext != nil else { return }
        do {
            try ReturnRepository.deleteEntry(entry, in: modelContext)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            toastMessage = nil
        }
    }
}

#Preview("Log Return") {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: ReturnItem.self, ReturnEntry.self, configurations: config)

    let brakePads = ReturnItem(
        partNumber: "BP-4421",
        itemName: "Ceramic Brake Pads",
        normalizedKey: "PN:BP-4421"
    )
    container.mainContext.insert(brakePads)
    let entry = ReturnEntry(
        item: nil,
        quantity: 2,
        category: .warranty,
        condition: .usedOrDefective,
        returnedAt: .now
    )
    container.mainContext.insert(entry)
    entry.item = brakePads

    return LogReturnView()
        .modelContainer(container)
}
