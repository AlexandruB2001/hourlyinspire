import Foundation

/// Checks player-made names and text for offensive words before they're saved.
/// The server runs the same check (`public.contains_offensive_words`), so keep
/// the two lists in step.
public enum ContentFilter {
    public static let notAllowedMessage = "That name isn't allowed. Please pick another."

    /// Offensive anywhere in the text, even inside another word.
    static let anywhere = [
        "fuck", "shit", "cunt", "nigg", "fagg", "bitch", "whore", "slut", "porn", "hitler", "nazi", "retard",
        "pussy", "penis", "vagina", "rapist", "tranny", "kike", "wank", "twat", "jizz", "dildo", "molest",
        "pedophil", "paedophil", "kill.?yourself",
    ]

    /// Offensive only as a word on its own ("class" and "pedometer" are fine).
    static let wholeWords = [
        "ass", "arse", "asshole", "cock", "dick", "cum", "tit", "tits", "sex", "sexy", "rape", "fag", "spic",
        "chink", "dyke", "kys", "anal", "nude", "nudes", "boob", "boobs", "bastard", "coon", "gook", "wetback",
        "negro", "pedo", "paedo",
    ]

    private static let anywherePattern = try! NSRegularExpression(pattern: "(" + anywhere.joined(separator: "|") + ")")
    private static let wholeWordPattern = try! NSRegularExpression(
        pattern: "(^|[^a-z])(" + wholeWords.joined(separator: "|") + ")([^a-z]|$)")

    /// Lower-cased, with common number-for-letter swaps undone ("sh1t" → "shit").
    static func normalized(_ text: String) -> String {
        let swaps: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t",
                                             "@": "a", "$": "s", "!": "i"]
        return String(text.lowercased().map { swaps[$0] ?? $0 })
    }

    public static func containsOffensiveWords(_ text: String) -> Bool {
        let value = normalized(text)
        let range = NSRange(value.startIndex..., in: value)
        return anywherePattern.firstMatch(in: value, range: range) != nil
            || wholeWordPattern.firstMatch(in: value, range: range) != nil
    }

    public static func isAllowed(_ texts: String...) -> Bool {
        !texts.contains(where: containsOffensiveWords)
    }
}

/// What a report is about.
public enum ReportKind: String, Codable, Hashable, Sendable {
    case user, team, group, challenge
}

public enum ReportReason: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case offensiveName = "offensive_name"
    case harassment
    case spam
    case cheating
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .offensiveName: return "Offensive name or text"
        case .harassment: return "Harassment or bullying"
        case .spam: return "Spam"
        case .cheating: return "Cheating"
        case .other: return "Something else"
        }
    }
}

/// A player, team, group or challenge someone can report. `name` is what the
/// reporter saw, so the report still makes sense if it's renamed later.
public struct ReportTarget: Identifiable, Hashable, Sendable {
    public let kind: ReportKind
    public let targetID: String?
    public let userID: UserID?
    public let name: String

    public init(kind: ReportKind, targetID: String? = nil, userID: UserID? = nil, name: String) {
        self.kind = kind
        self.targetID = targetID
        self.userID = userID
        self.name = name
    }

    public static func player(_ id: UserID, name: String) -> ReportTarget {
        ReportTarget(kind: .user, targetID: id.rawValue, userID: id, name: name)
    }

    public var id: String { "\(kind.rawValue):\(targetID ?? userID?.rawValue ?? name)" }
}

/// Someone the player has blocked, for the Blocked players list.
public struct BlockedPlayer: Identifiable, Hashable, Sendable {
    public let userID: UserID
    public let username: String
    public let avatarID: String
    public let blockedAt: Date?

    public init(userID: UserID, username: String, avatarID: String, blockedAt: Date? = nil) {
        self.userID = userID
        self.username = username
        self.avatarID = avatarID
        self.blockedAt = blockedAt
    }

    public var id: UserID { userID }
}
