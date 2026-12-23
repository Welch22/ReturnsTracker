import Foundation
import SwiftUI

enum ReturnCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case distributionCenter
    case keptInStore
    case core
    case warranty

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .distributionCenter:
            return "Distribution Center"
        case .keptInStore:
            return "Kept in Store"
        case .core:
            return "Core"
        case .warranty:
            return "Warranty"
        }
    }

    var shortName: String {
        switch self {
        case .distributionCenter:
            return "DC"
        case .keptInStore:
            return "In Store"
        case .core:
            return "Core"
        case .warranty:
            return "Warranty"
        }
    }

    var symbolName: String {
        switch self {
        case .distributionCenter:
            return "shippingbox.fill"
        case .keptInStore:
            return "storefront.fill"
        case .core:
            return "arrow.triangle.2.circlepath"
        case .warranty:
            return "checkmark.shield.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .distributionCenter:
            return .blue
        case .keptInStore:
            return .teal
        case .core:
            return .orange
        case .warranty:
            return .purple
        }
    }

    var defaultCondition: ReturnCondition {
        switch self {
        case .distributionCenter, .keptInStore:
            return .new
        case .core, .warranty:
            return .usedOrDefective
        }
    }
}

enum ReturnCondition: String, CaseIterable, Codable, Identifiable, Sendable {
    case new
    case usedOrDefective

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .new:
            return "New"
        case .usedOrDefective:
            return "Used / Defective"
        }
    }

    var shortName: String {
        switch self {
        case .new:
            return "New"
        case .usedOrDefective:
            return "Used / Def."
        }
    }

    var symbolName: String {
        switch self {
        case .new:
            return "checkmark.circle.fill"
        case .usedOrDefective:
            return "exclamationmark.triangle.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .new:
            return .green
        case .usedOrDefective:
            return .red
        }
    }
}

enum InsightsTimeframe: String, CaseIterable, Identifiable, Sendable {
    case sevenDays = "7D"
    case thirtyDays = "30D"
    case ninetyDays = "90D"
    case allTime = "All"

    var id: String { rawValue }

    var displayName: String { rawValue }

    var dayCount: Int? {
        switch self {
        case .sevenDays:
            return 7
        case .thirtyDays:
            return 30
        case .ninetyDays:
            return 90
        case .allTime:
            return nil
        }
    }
}

enum InsightsFocusFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case returnedAsNew
    case warranties
    case distributionCenter
    case keptInStore
    case cores

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all:
            return "All"
        case .returnedAsNew:
            return "Returned as New"
        case .warranties:
            return "Warranties"
        case .distributionCenter:
            return "Distribution Center"
        case .keptInStore:
            return "Kept in Store"
        case .cores:
            return "Cores"
        }
    }

    func matches(category: ReturnCategory, condition: ReturnCondition) -> Bool {
        switch self {
        case .all:
            return true
        case .returnedAsNew:
            return condition == .new
        case .warranties:
            return category == .warranty
        case .distributionCenter:
            return category == .distributionCenter
        case .keptInStore:
            return category == .keptInStore
        case .cores:
            return category == .core
        }
    }
}

enum HistoryConditionFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case new = "New"
    case usedOrDefective = "Used / Defective"

    var id: String { rawValue }

    var displayName: String { rawValue }

    func matches(_ condition: ReturnCondition) -> Bool {
        switch self {
        case .all:
            return true
        case .new:
            return condition == .new
        case .usedOrDefective:
            return condition == .usedOrDefective
        }
    }
}
