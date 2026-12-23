import SwiftData
import SwiftUI

struct EditReturnEntrySheet: View {
    private enum Field: Hashable {
        case partNumber
        case itemName
        case quantity
        case notes
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let entry: ReturnEntry
    let onDeleted: (() -> Void)?

    @State private var partNumber: String
    @State private var itemName: String
    @State private var quantity: Int
    @State private var quantityText: String
    @State private var category: ReturnCategory
    @State private var condition: ReturnCondition
    @State private var returnedAt: Date
    @State private var notes: String
    @State private var isShowingDeleteConfirmation = false
    @State private var errorMessage: String?

    @FocusState private var focusedField: Field?

    private static let maxQuantity = 9_999

    init(entry: ReturnEntry, onDeleted: (() -> Void)? = nil) {
        self.entry = entry
        self.onDeleted = onDeleted

        let isLiveEntry = !entry.isDeleted && entry.modelContext != nil
        let liveItem: ReturnItem? = {
            guard isLiveEntry,
                  let item = entry.item,
                  !item.isDeleted,
                  item.modelContext != nil
            else {
                return nil
            }
            return item
        }()

        let initialQuantity = isLiveEntry ? max(1, entry.quantity) : 1
        _partNumber = State(initialValue: liveItem?.partNumber ?? "")
        _itemName = State(initialValue: liveItem?.itemName ?? "")
        _quantity = State(initialValue: initialQuantity)
        _quantityText = State(initialValue: String(initialQuantity))
        _category = State(initialValue: isLiveEntry ? entry.category : .distributionCenter)
        _condition = State(initialValue: isLiveEntry ? entry.condition : .new)
        _returnedAt = State(initialValue: isLiveEntry ? entry.returnedAt : Date())
        _notes = State(initialValue: isLiveEntry ? entry.notes : "")
    }

    private var resolvedQuantity: Int? {
        let digitsOnly = quantityText.filter(\.isNumber)
        guard let parsed = Int(digitsOnly), parsed >= 1 else {
            return nil
        }
        return min(parsed, Self.maxQuantity)
    }

    private var canSave: Bool {
        ItemKeyNormalizer.makeKey(partNumber: partNumber, itemName: itemName) != nil
            && (resolvedQuantity ?? 0) >= 1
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
                    Text("Item")
                } footer: {
                    Text("Enter a part number, item name, or both. Updating the identifier moves this return to the matching item.")
                }

                Section("Return Details") {
                    HStack(spacing: 12) {
                        Text("Quantity")
                        Spacer()
                        TextField("1", text: $quantityText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(minWidth: 68)
                            .focused($focusedField, equals: .quantity)
                            .accessibilityLabel("Quantity value")
                        Stepper("Quantity", value: $quantity, in: 1...Self.maxQuantity)
                            .labelsHidden()
                    }

                    Picker("Return Type", selection: $category) {
                        ForEach(ReturnCategory.allCases) { option in
                            Label(option.displayName, systemImage: option.symbolName)
                                .tag(option)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Condition")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Picker("Condition", selection: $condition) {
                            ForEach(ReturnCondition.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 2)

                    DatePicker(
                        "Return Date",
                        selection: $returnedAt,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }

                Section("Notes") {
                    TextField(
                        "Optional notes (reason, defect, reference…)",
                        text: $notes,
                        axis: .vertical
                    )
                    .lineLimit(3...6)
                    .focused($focusedField, equals: .notes)
                }

                Section {
                    Button(role: .destructive) {
                        isShowingDeleteConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            Label("Delete Return Entry", systemImage: "trash")
                                .fontWeight(.medium)
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Edit Return")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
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
            .onChange(of: quantity) { _, newValue in
                let formatted = String(newValue)
                if quantityText != formatted {
                    quantityText = formatted
                }
            }
            .onChange(of: quantityText) { _, newValue in
                let filtered = newValue.filter(\.isNumber)
                if filtered != newValue {
                    quantityText = filtered
                    return
                }
                if filtered.count > 5 {
                    quantity = Self.maxQuantity
                    quantityText = String(Self.maxQuantity)
                    return
                }
                guard let parsed = Int(filtered) else { return }
                if parsed >= 1 {
                    let clamped = min(parsed, Self.maxQuantity)
                    if quantity != clamped {
                        quantity = clamped
                    }
                    if clamped != parsed {
                        quantityText = String(clamped)
                    }
                }
            }
            .onChange(of: focusedField) { _, newFocus in
                if newFocus != .quantity && resolvedQuantity == nil {
                    quantityText = String(max(1, quantity))
                }
            }
            .confirmationDialog(
                "Delete Return Entry?",
                isPresented: $isShowingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Entry", role: .destructive) {
                    deleteEntry()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This return entry will be permanently removed.")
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
    }

    private func saveChanges() {
        guard !entry.isDeleted, entry.modelContext != nil else {
            dismiss()
            return
        }
        guard let finalQuantity = resolvedQuantity else { return }
        do {
            try ReturnRepository.updateEntry(
                entry,
                in: modelContext,
                partNumber: partNumber,
                itemName: itemName,
                quantity: finalQuantity,
                category: category,
                condition: condition,
                returnedAt: returnedAt,
                notes: notes
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteEntry() {
        guard !entry.isDeleted, entry.modelContext != nil else {
            dismiss()
            return
        }
        do {
            try ReturnRepository.deleteEntry(entry, in: modelContext)
            dismiss()
            onDeleted?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview("Edit Return Entry") {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: ReturnItem.self, ReturnEntry.self, configurations: config)
    let item = ReturnItem(
        partNumber: "BP-4421",
        itemName: "Ceramic Brake Pads",
        normalizedKey: "PN:BP-4421"
    )
    container.mainContext.insert(item)
    let entry = ReturnEntry(
        item: nil,
        quantity: 2,
        category: .warranty,
        condition: .usedOrDefective,
        returnedAt: .now,
        notes: "Squealing after install"
    )
    container.mainContext.insert(entry)
    entry.item = item

    return EditReturnEntrySheet(entry: entry)
        .modelContainer(container)
}
