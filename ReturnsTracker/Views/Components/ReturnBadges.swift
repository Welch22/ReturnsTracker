import SwiftUI

struct CategoryBadge: View {
    let category: ReturnCategory
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: category.symbolName)
                .font(.caption2.weight(.semibold))
            Text(compact ? category.shortName : category.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(category.tintColor)
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(category.tintColor.opacity(0.14))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(category.displayName)
    }
}

struct ConditionPill: View {
    let condition: ReturnCondition
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: condition.symbolName)
                .font(.caption2.weight(.semibold))
            Text(compact ? condition.shortName : condition.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(condition.tintColor)
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(condition.tintColor.opacity(0.14))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(condition.displayName)
    }
}

struct FilterChip: View {
    let title: String
    var systemImage: String? = nil
    let isSelected: Bool
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(isSelected ? tint : Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? Color.clear : Color(uiColor: .separator).opacity(0.45),
                        lineWidth: 1
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ConfirmationToast: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.green)
            Text(message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color(uiColor: .separator).opacity(0.35), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}

#Preview("Shared Badges & Controls") {
    VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 8) {
            ForEach(ReturnCategory.allCases) { category in
                CategoryBadge(category: category, compact: true)
            }
        }
        HStack(spacing: 8) {
            ForEach(ReturnCondition.allCases) { condition in
                ConditionPill(condition: condition)
            }
        }
        HStack(spacing: 8) {
            FilterChip(title: "All", isSelected: true) {}
            FilterChip(
                title: "Warranty",
                systemImage: ReturnCategory.warranty.symbolName,
                isSelected: false,
                tint: ReturnCategory.warranty.tintColor
            ) {}
        }
        ConfirmationToast(message: "Logged 2× BP-4421 • Warranty")
    }
    .padding()
    .background(Color(uiColor: .systemGroupedBackground))
}
