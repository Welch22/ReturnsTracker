import Foundation

struct ItemSuggestionCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    let partNumber: String
    let itemName: String
    let entryCount: Int
}

enum ItemKeyNormalizer {
    static func cleanWhitespace(_ value: String) -> String {
        value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func normalizedPartNumber(_ partNumber: String) -> String {
        cleanWhitespace(partNumber).uppercased()
    }

    static func makeKey(partNumber: String, itemName: String) -> String? {
        let normalizedPart = normalizedPartNumber(partNumber)
        if !normalizedPart.isEmpty {
            return "PN:\(normalizedPart)"
        }

        let normalizedName = cleanWhitespace(itemName).lowercased()
        if !normalizedName.isEmpty {
            return "NAME:\(normalizedName)"
        }

        return nil
    }

    static func rankSuggestions(
        query: String,
        candidates: [ItemSuggestionCandidate],
        limit: Int = 5
    ) -> [ItemSuggestionCandidate] {
        let cleanedQuery = cleanWhitespace(query).lowercased()
        guard !cleanedQuery.isEmpty, limit > 0 else {
            return []
        }

        let ranked: [(candidate: ItemSuggestionCandidate, tier: Int, primarySort: String, secondarySort: String)] =
            candidates.compactMap { candidate in
                guard candidate.entryCount > 0 else {
                    return nil
                }

                let cleanedPart = cleanWhitespace(candidate.partNumber).lowercased()
                let cleanedName = cleanWhitespace(candidate.itemName).lowercased()

                let tier: Int
                if !cleanedPart.isEmpty && cleanedPart.hasPrefix(cleanedQuery) {
                    tier = 0
                } else if !cleanedName.isEmpty && cleanedName.hasPrefix(cleanedQuery) {
                    tier = 1
                } else if !cleanedPart.isEmpty && cleanedPart.contains(cleanedQuery) {
                    tier = 2
                } else if !cleanedName.isEmpty && cleanedName.contains(cleanedQuery) {
                    tier = 3
                } else {
                    return nil
                }

                let primarySort = cleanedPart.isEmpty ? cleanedName : cleanedPart
                return (candidate, tier, primarySort, cleanedName)
            }

        let sorted = ranked.sorted { lhs, rhs in
            if lhs.tier != rhs.tier {
                return lhs.tier < rhs.tier
            }
            if lhs.candidate.entryCount != rhs.candidate.entryCount {
                return lhs.candidate.entryCount > rhs.candidate.entryCount
            }
            if lhs.primarySort != rhs.primarySort {
                return lhs.primarySort < rhs.primarySort
            }
            if lhs.secondarySort != rhs.secondarySort {
                return lhs.secondarySort < rhs.secondarySort
            }
            return lhs.candidate.id.uuidString < rhs.candidate.id.uuidString
        }

        return Array(sorted.prefix(limit).map(\.candidate))
    }
}
