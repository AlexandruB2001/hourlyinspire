import Foundation

/// Rules for step challenges, mirrored by the database
/// (20261129000001_step_challenges.sql, 20261129000002_challenge_custom_dates.sql).
///
/// A challenge is a private step race of 1 to 28 days, with start and end
/// dates the creator picks on a calendar. People ask to join with its code and
/// the creator accepts them; members see each other's totals for the
/// challenge's dates only. They don't become friends.
public enum ChallengeRules {
    /// Longest challenge, in days (4 weeks).
    public static let maxDays = 28
    /// Running and upcoming challenges (and requests) a player can have at once.
    public static let maxOpen = 5
    public static let maxMembers = 100
    /// How far ahead a challenge can start.
    public static let latestStartOffset = 30
    /// Quick lengths offered next to the calendar, in days.
    public static let presetLengths = [7, 14, 21, 28]

    /// Prefix of the text in a challenge's QR code.
    public static let qrPrefix = "walkscape://challenge/"

    public static func qrPayload(code: String) -> String { qrPrefix + code }

    /// A valid code from typed text or a scanned challenge QR code, or nil.
    public static func code(from raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix(qrPrefix) { text = String(text.dropFirst(qrPrefix.count)) }
        return GroupRules.code(from: text)
    }

    /// Names follow the same rules as group names.
    public static func cleanName(_ raw: String) -> String? { GroupRules.cleanName(raw) }

    /// The last day of a challenge starting on `start` that lasts `days` days.
    public static func endDay(start: LocalDay, days: Int) -> LocalDay { start.adding(days: max(1, days) - 1) }

    /// Days the start can be picked from.
    public static func startRange(today: LocalDay) -> ClosedRange<LocalDay> { today...today.adding(days: latestStartOffset) }

    /// Days the end can be picked from, for a challenge starting on `start`.
    public static func endRange(start: LocalDay) -> ClosedRange<LocalDay> { start...start.adding(days: maxDays - 1) }

    /// `end` moved into the allowed range for `start` (when the start changes).
    public static func clampEnd(_ end: LocalDay, start: LocalDay) -> LocalDay {
        let range = endRange(start: start)
        return min(max(end, range.lowerBound), range.upperBound)
    }

    /// Whether the server will accept these dates.
    public static func isValid(start: LocalDay, end: LocalDay, today: LocalDay) -> Bool {
        startRange(today: today).contains(start) && endRange(start: start).contains(end)
    }

    /// "1 day", "10 days", "2 weeks".
    public static func lengthText(start: LocalDay, end: LocalDay) -> String {
        let days = start.days(until: end) + 1
        if days == 1 { return "1 day" }
        if days % 7 == 0 { return days == 7 ? "1 week" : "\(days / 7) weeks" }
        return "\(days) days"
    }
}

extension LocalDay {
    /// Whole calendar days from `self` to `other` (negative if `other` is earlier).
    public func days(until other: LocalDay) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let from = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        let to = calendar.date(from: DateComponents(year: other.year, month: other.month, day: other.day))!
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }
}

/// Where a challenge is on a given day.
public enum ChallengePhase: Hashable, Sendable {
    /// Starts in `days` days.
    case upcoming(days: Int)
    /// On day `day` of `of`.
    case running(day: Int, of: Int)
    case finished
}

/// A challenge the player is in or has asked to join.
public struct StepChallenge: Identifiable, Hashable, Sendable {
    public enum Status: String, Hashable, Sendable {
        /// Asked to join; waiting for the creator.
        case pending
        /// Accepted (or the creator).
        case active
    }

    public let id: String
    public let name: String
    public let joinCode: String
    public let start: LocalDay
    public let end: LocalDay
    public let weeks: Int
    public let memberCount: Int
    /// Requests waiting for an answer (only counted for the owner).
    public let pendingCount: Int
    public let isOwner: Bool
    public let status: Status

    public init(id: String, name: String, joinCode: String, start: LocalDay, end: LocalDay, weeks: Int, memberCount: Int,
                pendingCount: Int, isOwner: Bool, status: Status) {
        self.id = id
        self.name = name
        self.joinCode = joinCode
        self.start = start
        self.end = end
        self.weeks = weeks
        self.memberCount = memberCount
        self.pendingCount = pendingCount
        self.isOwner = isOwner
        self.status = status
    }

    public var totalDays: Int { start.days(until: end) + 1 }

    public func phase(on today: LocalDay) -> ChallengePhase {
        if today < start { return .upcoming(days: today.days(until: start)) }
        if today > end { return .finished }
        return .running(day: start.days(until: today) + 1, of: totalDays)
    }

    /// How far through the challenge `today` is, 0...1.
    public func progress(on today: LocalDay) -> Double {
        switch phase(on: today) {
        case .upcoming: return 0
        case .finished: return 1
        case .running(let day, let of): return Double(day) / Double(max(of, 1))
        }
    }

    /// "Starts tomorrow", "Day 3 of 14", "Finished".
    public func phaseText(on today: LocalDay) -> String {
        switch phase(on: today) {
        case .upcoming(let days): return days == 1 ? "Starts tomorrow" : "Starts in \(days) days"
        case .running(let day, let of): return day == of ? "Last day!" : "Day \(day) of \(of)"
        case .finished: return "Finished"
        }
    }
}

/// What a code leads to, before asking to join.
public struct ChallengePreview: Identifiable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let start: LocalDay
    public let end: LocalDay
    public let weeks: Int
    public let memberCount: Int
    public let ownerName: String
    /// Nil when the player hasn't asked yet.
    public let myStatus: StepChallenge.Status?

    public init(id: String, code: String, name: String, start: LocalDay, end: LocalDay, weeks: Int, memberCount: Int,
                ownerName: String, myStatus: StepChallenge.Status?) {
        self.id = id
        self.code = code
        self.name = name
        self.start = start
        self.end = end
        self.weeks = weeks
        self.memberCount = memberCount
        self.ownerName = ownerName
        self.myStatus = myStatus
    }
}

/// Someone asking to join, for the creator to answer.
public struct ChallengeRequest: Identifiable, Hashable, Sendable {
    public let userID: UserID
    public let username: String
    public let avatarID: String
    public let requestedAt: Date?

    public var id: UserID { userID }

    public init(userID: UserID, username: String, avatarID: String, requestedAt: Date?) {
        self.userID = userID
        self.username = username
        self.avatarID = avatarID
        self.requestedAt = requestedAt
    }
}

/// One member's line in a challenge, ranked by steps.
public struct ChallengeStanding: Identifiable, Hashable, Sendable {
    public let userID: UserID
    public let username: String
    public let avatarID: String
    public let rank: Int
    public let steps: Int
    public let meters: Int
    public let todaySteps: Int
    public let estimated: Bool
    public let updatedAt: Date?
    public let isMe: Bool
    public let isOwner: Bool
    /// Only ever true on your own line: one of your days is held for review.
    public let underReview: Bool

    public var id: UserID { userID }

    public init(userID: UserID, username: String, avatarID: String, rank: Int, steps: Int, meters: Int, todaySteps: Int,
                estimated: Bool, updatedAt: Date?, isMe: Bool, isOwner: Bool, underReview: Bool = false) {
        self.userID = userID
        self.username = username
        self.avatarID = avatarID
        self.rank = rank
        self.steps = steps
        self.meters = meters
        self.todaySteps = todaySteps
        self.estimated = estimated
        self.updatedAt = updatedAt
        self.isMe = isMe
        self.isOwner = isOwner
        self.underReview = underReview
    }

    /// The member on the shared trail, placed by their challenge distance.
    public var trackParticipant: TrackParticipant {
        TrackParticipant(id: userID, name: username, avatarID: avatarID, distanceMeters: meters,
                         isDistanceEstimated: estimated, updatedAt: updatedAt, isCurrentUser: isMe)
    }
}

extension Array where Element == ChallengeStanding {
    /// Steps between the player and the member just above them, or nil when
    /// they lead (or aren't on the board).
    public var stepsToNextPlace: Int? {
        guard let mine = firstIndex(where: \.isMe), mine > 0 else { return nil }
        return Swift.max(0, self[mine - 1].steps - self[mine].steps) + 1
    }
}

/// A friend asking the player to join a challenge.
public struct ChallengeInvite: Identifiable, Hashable, Sendable {
    public let challengeID: String
    public let name: String
    public let start: LocalDay
    public let end: LocalDay
    public let memberCount: Int
    public let inviterName: String

    public var id: String { challengeID }

    public init(challengeID: String, name: String, start: LocalDay, end: LocalDay, memberCount: Int, inviterName: String) {
        self.challengeID = challengeID
        self.name = name
        self.start = start
        self.end = end
        self.memberCount = memberCount
        self.inviterName = inviterName
    }
}

/// Where a friend stands in a challenge, for the invite list.
public enum FriendChallengeStatus: String, Hashable, Sendable {
    /// Invited, not answered yet.
    case invited
    /// Asked to join (or accepted a member's invite); the creator decides.
    case pending
    /// In the challenge.
    case active

    public var label: String {
        switch self {
        case .invited: return "Invited"
        case .pending: return "Waiting for approval"
        case .active: return "Joined"
        }
    }
}

public enum ChallengeError: Error, Hashable, Sendable {
    case notSignedIn
    case notFound
    case limitReached
    case full
    case ended
    case insufficientCoins
    case invalidName
    case invalidDates
    case notOwner
    case notFriends
    case needsCloudSave
    case updateApp
    case network(String)

    public var message: String {
        switch self {
        case .notSignedIn: return "Sign in to use challenges."
        case .notFound: return "No challenge has that code. Check it and try again."
        case .limitReached:
            return "You can be in \(ChallengeRules.maxOpen) running or upcoming challenges at once. Leave one first."
        case .full: return "That challenge is full."
        case .ended: return "That challenge has finished."
        case .insufficientCoins: return "You don't have enough coins yet. Walk a little more!"
        case .invalidName: return "Challenge names need 3–40 letters, numbers or spaces."
        case .invalidDates:
            return "Challenges last 1 day to 4 weeks and start within the next \(ChallengeRules.latestStartOffset) days."
        case .notOwner: return "Only the challenge's creator can do that."
        case .notFriends: return "You can only invite your friends."
        case .needsCloudSave: return "Your progress hasn't reached the server yet. Try again in a moment."
        case .updateApp: return "Update Walkscape to do that."
        case .network(let message): return message.isEmpty ? "That didn't go through." : message
        }
    }

    /// The error for a message the server raised.
    public init(serverMessage message: String) {
        switch message {
        case "challenge_not_found": self = .notFound
        case "challenge_limit": self = .limitReached
        case "challenge_full": self = .full
        case "challenge_ended": self = .ended
        case "insufficient_coins": self = .insufficientCoins
        case "invalid_challenge_name": self = .invalidName
        case "name_not_allowed": self = .network(ContentFilter.notAllowedMessage)
        case "invalid_challenge_weeks", "invalid_challenge_start", "invalid_challenge_dates": self = .invalidDates
        case "not_challenge_owner", "use_leave_challenge": self = .notOwner
        case "not_friends": self = .notFriends
        case "no_cloud_save": self = .needsCloudSave
        case "update_app": self = .updateApp
        case "not_authenticated": self = .notSignedIn
        default: self = .network(message)
        }
    }
}

public protocol ChallengeRepository: Sendable {
    func myChallenges() async throws -> [StepChallenge]
    func createChallenge(requestID: UUID, name: String, start: LocalDay, end: LocalDay) async throws -> String
    func preview(code: String) async throws -> ChallengePreview?
    func requestToJoin(code: String) async throws -> StepChallenge.Status
    func requests(challengeID: String) async throws -> [ChallengeRequest]
    func respond(challengeID: String, to user: UserID, accept: Bool) async throws
    func leave(challengeID: String) async throws
    func remove(member: UserID, from challengeID: String) async throws
    func standings(challengeID: String, today: LocalDay) async throws -> [ChallengeStanding]
    func invite(friend: UserID, to challengeID: String) async throws -> FriendChallengeStatus
    func friendStatuses(challengeID: String) async throws -> [UserID: FriendChallengeStatus]
    func myInvites() async throws -> [ChallengeInvite]
    /// Nil after declining.
    func respondToInvite(challengeID: String, accept: Bool) async throws -> StepChallenge.Status?
}
