import SwiftUI

extension ResidualCategory {
    static let meterOrder: [ResidualCategory] = [
        .bundle, .support, .containers, .cache, .preferences, .logs, .launchAgent, .other,
    ]

    var shortLabel: String {
        switch self {
        case .bundle: String(localized: "app")
        case .cache: String(localized: "cache")
        case .preferences: String(localized: "prefs")
        case .logs: String(localized: "logs")
        case .containers: String(localized: "container")
        case .support: String(localized: "support")
        case .launchAgent: String(localized: "agent")
        case .other: String(localized: "other")
        }
    }

    var tint: Color {
        switch self {
        case .bundle: .blue
        case .support: .indigo
        case .containers: .purple
        case .cache: .teal
        case .preferences: .mint
        case .logs: .brown
        case .launchAgent: .orange
        case .other: .gray
        }
    }
}

extension SafetyLevel {
    var displayLabel: String {
        switch self {
        case .safe: String(localized: "safe to delete")
        case .caution: String(localized: "use caution")
        case .risky: String(localized: "risky")
        }
    }

    var badgeLabel: String {
        switch self {
        case .safe: String(localized: "safe")
        case .caution: String(localized: "caution")
        case .risky: String(localized: "risky")
        }
    }

    var tint: Color {
        switch self {
        case .safe: .green
        case .caution: .orange
        case .risky: .red
        }
    }
}

struct CategoryTag: View {
    let category: ResidualCategory

    var body: some View {
        Text(category.shortLabel)
            .font(.caption2.weight(.medium))
            .monospaced()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(category.tint.opacity(0.18), in: Capsule())
            .foregroundStyle(category.tint)
    }
}

struct SafetyBadge: View {
    let safety: SafetyLevel

    var body: some View {
        Text(safety.badgeLabel)
            .font(.caption2.weight(.semibold))
            .monospaced()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(safety.tint.opacity(0.18), in: Capsule())
            .foregroundStyle(safety.tint)
    }
}

struct PathHighlighter {
    static func leaf(_ leaf: String, tokens: [String]) -> AttributedString {
        var attributed = AttributedString()
        let lower = leaf.lowercased()
        let characters = Array(leaf)
        let lowerCharacters = Array(lower)
        var cursor = 0

        while cursor < characters.count {
            var best = -1
            var bestLength = 0
            for token in tokens where token.count >= 3 {
                let tokenCharacters = Array(token)
                guard let found = firstIndex(of: tokenCharacters, in: lowerCharacters, from: cursor) else {
                    continue
                }
                if best == -1 || found < best || (found == best && tokenCharacters.count > bestLength) {
                    best = found
                    bestLength = tokenCharacters.count
                }
            }
            if best == -1 {
                attributed += AttributedString(String(characters[cursor...]))
                break
            }
            if best > cursor {
                attributed += AttributedString(String(characters[cursor..<best]))
            }
            var mark = AttributedString(String(characters[best..<(best + bestLength)]))
            mark.font = .body.monospaced().weight(.semibold)
            attributed += mark
            cursor = best + bestLength
        }
        return attributed
    }

    private static func firstIndex(of needle: [Character], in haystack: [Character], from start: Int) -> Int? {
        guard !needle.isEmpty, start < haystack.count else { return nil }
        let limit = haystack.count - needle.count
        guard limit >= start else { return nil }
        for begin in start...limit {
            var matched = true
            for offset in 0..<needle.count where haystack[begin + offset] != needle[offset] {
                matched = false
                break
            }
            if matched { return begin }
        }
        return nil
    }

    static func split(_ path: String) -> (dir: String, leaf: String) {
        guard let index = path.lastIndex(of: "/") else { return ("", path) }
        return (String(path[...index]), String(path[path.index(after: index)...]))
    }
}
