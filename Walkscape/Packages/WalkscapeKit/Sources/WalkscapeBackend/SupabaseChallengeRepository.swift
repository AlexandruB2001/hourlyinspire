import Foundation
import WalkscapeDomain

/// `ChallengeRepository` backed by the step challenge database functions
/// (every check happens on the server).
public struct SupabaseChallengeRepository: ChallengeRepository {
    private let api: SupabaseAPI

    public init(api: SupabaseAPI) {
        self.api = api
    }

    public func myChallenges() async throws -> [StepChallenge] {
        struct Row: Decodable {
            let id: String
            let name: String
            let join_code: String
            let start_date: String
            let end_date: String
            let weeks: Int
            let member_count: Int
            let pending_count: Int
            let is_owner: Bool
            let status: String
        }
        let rows: [Row] = try await run { try await api.call("my_challenges") }
        return rows.compactMap { row in
            guard let start = LocalDay(isoString: row.start_date), let end = LocalDay(isoString: row.end_date) else { return nil }
            return StepChallenge(id: row.id, name: row.name, joinCode: row.join_code, start: start, end: end, weeks: row.weeks,
                                 memberCount: row.member_count, pendingCount: row.pending_count, isOwner: row.is_owner,
                                 status: StepChallenge.Status(rawValue: row.status) ?? .pending)
        }
    }

    public func createChallenge(requestID: UUID, name: String, start: LocalDay, end: LocalDay) async throws -> String {
        struct Params: Encodable { let p_request_id: String; let p_name: String; let p_start: String; let p_end: String }
        return try await run {
            try await api.call("create_challenge", Params(p_request_id: requestID.uuidString.lowercased(), p_name: name,
                                                          p_start: start.isoString, p_end: end.isoString))
        }
    }

    public func preview(code: String) async throws -> ChallengePreview? {
        struct Params: Encodable { let p_code: String }
        struct Row: Decodable {
            let id: String
            let name: String
            let start_date: String
            let end_date: String
            let weeks: Int
            let member_count: Int
            let owner_name: String?
            let my_status: String
        }
        let rows: [Row] = try await run { try await api.call("preview_challenge", Params(p_code: code)) }
        return rows.first.flatMap { row in
            guard let start = LocalDay(isoString: row.start_date), let end = LocalDay(isoString: row.end_date) else { return nil }
            return ChallengePreview(id: row.id, code: code, name: row.name, start: start, end: end, weeks: row.weeks,
                                    memberCount: row.member_count, ownerName: row.owner_name ?? "",
                                    myStatus: StepChallenge.Status(rawValue: row.my_status))
        }
    }

    public func requestToJoin(code: String) async throws -> StepChallenge.Status {
        struct Params: Encodable { let p_code: String }
        let status: String = try await run { try await api.call("request_challenge", Params(p_code: code)) }
        return StepChallenge.Status(rawValue: status) ?? .pending
    }

    public func requests(challengeID: String) async throws -> [ChallengeRequest] {
        struct Params: Encodable { let p_challenge_id: String }
        struct Row: Decodable {
            let user_id: String
            let username: String
            let avatar_id: String
            let requested_at: Date?
        }
        let rows: [Row] = try await run { try await api.call("challenge_requests", Params(p_challenge_id: challengeID)) }
        return rows.map {
            ChallengeRequest(userID: UserID($0.user_id.lowercased()), username: $0.username, avatarID: $0.avatar_id,
                             requestedAt: $0.requested_at)
        }
    }

    public func respond(challengeID: String, to user: UserID, accept: Bool) async throws {
        struct Params: Encodable { let p_challenge_id: String; let p_user_id: String; let p_accept: Bool }
        try await run {
            try await api.call("respond_challenge_request",
                               Params(p_challenge_id: challengeID, p_user_id: user.rawValue, p_accept: accept))
        }
    }

    public func leave(challengeID: String) async throws {
        struct Params: Encodable { let p_challenge_id: String }
        try await run { try await api.call("leave_challenge", Params(p_challenge_id: challengeID)) }
    }

    public func remove(member: UserID, from challengeID: String) async throws {
        struct Params: Encodable { let p_challenge_id: String; let p_user_id: String }
        try await run {
            try await api.call("remove_challenge_member", Params(p_challenge_id: challengeID, p_user_id: member.rawValue))
        }
    }

    public func standings(challengeID: String, today: LocalDay) async throws -> [ChallengeStanding] {
        struct Params: Encodable { let p_challenge_id: String; let p_today: String }
        struct Row: Decodable {
            let user_id: String
            let username: String
            let avatar_id: String
            let rank: Int
            let steps: Int
            let distance_meters: Int
            let today_steps: Int
            let estimated: Bool
            let updated_at: Date?
            let is_me: Bool
            let is_owner: Bool
            let under_review: Bool
        }
        let rows: [Row] = try await run {
            try await api.call("challenge_standings", Params(p_challenge_id: challengeID, p_today: today.isoString))
        }
        return rows.map {
            ChallengeStanding(userID: UserID($0.user_id.lowercased()), username: $0.username, avatarID: $0.avatar_id,
                              rank: $0.rank, steps: $0.steps, meters: $0.distance_meters, todaySteps: $0.today_steps,
                              estimated: $0.estimated, updatedAt: $0.updated_at, isMe: $0.is_me, isOwner: $0.is_owner,
                              underReview: $0.under_review)
        }
    }

    public func invite(friend: UserID, to challengeID: String) async throws -> FriendChallengeStatus {
        struct Params: Encodable { let p_challenge_id: String; let p_user_id: String }
        let status: String = try await run {
            try await api.call("invite_to_challenge", Params(p_challenge_id: challengeID, p_user_id: friend.rawValue))
        }
        return FriendChallengeStatus(rawValue: status) ?? .invited
    }

    public func friendStatuses(challengeID: String) async throws -> [UserID: FriendChallengeStatus] {
        struct Params: Encodable { let p_challenge_id: String }
        struct Row: Decodable { let user_id: String; let status: String }
        let rows: [Row] = try await run { try await api.call("challenge_friend_statuses", Params(p_challenge_id: challengeID)) }
        var statuses: [UserID: FriendChallengeStatus] = [:]
        for row in rows {
            if let status = FriendChallengeStatus(rawValue: row.status) { statuses[UserID(row.user_id.lowercased())] = status }
        }
        return statuses
    }

    public func myInvites() async throws -> [ChallengeInvite] {
        struct Row: Decodable {
            let challenge_id: String
            let name: String
            let start_date: String
            let end_date: String
            let member_count: Int
            let inviter_name: String
        }
        let rows: [Row] = try await run { try await api.call("my_challenge_invites") }
        return rows.compactMap { row in
            guard let start = LocalDay(isoString: row.start_date), let end = LocalDay(isoString: row.end_date) else { return nil }
            return ChallengeInvite(challengeID: row.challenge_id, name: row.name, start: start, end: end,
                                   memberCount: row.member_count, inviterName: row.inviter_name)
        }
    }

    public func respondToInvite(challengeID: String, accept: Bool) async throws -> StepChallenge.Status? {
        struct Params: Encodable { let p_challenge_id: String; let p_accept: Bool }
        let status: String? = try await run {
            try await api.call("respond_challenge_invite", Params(p_challenge_id: challengeID, p_accept: accept))
        }
        return status.flatMap(StepChallenge.Status.init(rawValue:))
    }

    private func run<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as BackendError {
            throw Self.map(error)
        }
    }

    static func map(_ error: BackendError) -> ChallengeError {
        switch error {
        case .notSignedIn: return .notSignedIn
        case .network(let message): return .network(message)
        case .server(_, _, let message): return ChallengeError(serverMessage: message)
        case .invalidResponse, .decoding: return .network("Unexpected response from the server")
        }
    }
}
