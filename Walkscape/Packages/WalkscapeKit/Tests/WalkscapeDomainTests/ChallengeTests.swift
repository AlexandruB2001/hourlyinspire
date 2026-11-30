import XCTest
@testable import WalkscapeDomain

final class ChallengeTests: XCTestCase {
    private func challenge(start: LocalDay, weeks: Int) -> StepChallenge {
        StepChallenge(id: "c", name: "Office Steps", joinCode: "AB3K9Z", start: start,
                      end: ChallengeRules.endDay(start: start, days: weeks * 7), weeks: weeks, memberCount: 3,
                      pendingCount: 0, isOwner: true, status: .active)
    }

    func testCostAndChargeKeyMatchTheServer() {
        XCTAssertEqual(CreationCosts.challenge, 25)
        let request = UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000ABCD")!
        XCTAssertEqual(CreationCosts.chargeKey(.challenge, requestID: request), "challenge-0a1b2c3d-0000-4000-8000-00000000abcd")
    }

    func testDatesPickedOnACalendar() {
        let start = LocalDay(year: 2026, month: 11, day: 30)
        XCTAssertEqual(ChallengeRules.endDay(start: start, days: 7), LocalDay(year: 2026, month: 12, day: 6))
        XCTAssertEqual(ChallengeRules.endDay(start: start, days: 28), LocalDay(year: 2026, month: 12, day: 27))
        XCTAssertEqual(ChallengeRules.endDay(start: start, days: 1), start, "a one-day challenge ends the day it starts")
        XCTAssertEqual(challenge(start: start, weeks: 2).totalDays, 14)

        let today = LocalDay(year: 2026, month: 11, day: 29)
        XCTAssertEqual(ChallengeRules.startRange(today: today), today...LocalDay(year: 2026, month: 12, day: 29), "30 days ahead")
        XCTAssertEqual(ChallengeRules.endRange(start: start), start...LocalDay(year: 2026, month: 12, day: 27), "28 days long at most")
        XCTAssertTrue(ChallengeRules.isValid(start: today, end: today, today: today))
        XCTAssertTrue(ChallengeRules.isValid(start: start, end: start.adding(days: 9), today: today), "any length, not just weeks")
        XCTAssertFalse(ChallengeRules.isValid(start: start, end: start.adding(days: 28), today: today), "over 4 weeks")
        XCTAssertFalse(ChallengeRules.isValid(start: start, end: start.adding(days: -1), today: today), "ends before it starts")
        XCTAssertFalse(ChallengeRules.isValid(start: today.adding(days: 31), end: today.adding(days: 31), today: today))
        XCTAssertFalse(ChallengeRules.isValid(start: today.adding(days: -1), end: today, today: today), "starts in the past")

        // Moving the start drags the end back into range.
        XCTAssertEqual(ChallengeRules.clampEnd(start.adding(days: 40), start: start), start.adding(days: 27))
        XCTAssertEqual(ChallengeRules.clampEnd(start.adding(days: -3), start: start), start)
        XCTAssertEqual(ChallengeRules.clampEnd(start.adding(days: 5), start: start), start.adding(days: 5))
    }

    func testLengthText() {
        let start = LocalDay(year: 2026, month: 11, day: 30)
        XCTAssertEqual(ChallengeRules.lengthText(start: start, end: start), "1 day")
        XCTAssertEqual(ChallengeRules.lengthText(start: start, end: start.adding(days: 9)), "10 days")
        XCTAssertEqual(ChallengeRules.lengthText(start: start, end: start.adding(days: 6)), "1 week")
        XCTAssertEqual(ChallengeRules.lengthText(start: start, end: start.adding(days: 20)), "3 weeks")
    }

    func testPhases() {
        let start = LocalDay(year: 2026, month: 11, day: 30)
        let race = challenge(start: start, weeks: 2)
        XCTAssertEqual(race.phase(on: start.adding(days: -1)), .upcoming(days: 1))
        XCTAssertEqual(race.phaseText(on: start.adding(days: -1)), "Starts tomorrow")
        XCTAssertEqual(race.phaseText(on: start.adding(days: -3)), "Starts in 3 days")
        XCTAssertEqual(race.phase(on: start), .running(day: 1, of: 14))
        XCTAssertEqual(race.phaseText(on: start.adding(days: 4)), "Day 5 of 14")
        XCTAssertEqual(race.phaseText(on: race.end), "Last day!")
        XCTAssertEqual(race.phase(on: race.end.adding(days: 1)), .finished)
        XCTAssertEqual(race.progress(on: start.adding(days: -2)), 0)
        XCTAssertEqual(race.progress(on: start.adding(days: 6)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(race.progress(on: race.end.adding(days: 3)), 1)
    }

    func testDaysAcrossMonthsAndYears() {
        XCTAssertEqual(LocalDay(year: 2026, month: 12, day: 30).days(until: LocalDay(year: 2027, month: 1, day: 2)), 3)
        XCTAssertEqual(LocalDay(year: 2027, month: 1, day: 2).days(until: LocalDay(year: 2026, month: 12, day: 30)), -3)
    }

    func testCodesFromTypingAndBothQRCodes() {
        XCTAssertEqual(ChallengeRules.code(from: " ab3-k9z "), "AB3K9Z")
        XCTAssertEqual(ChallengeRules.code(from: ChallengeRules.qrPayload(code: "XY7Q2M")), "XY7Q2M")
        XCTAssertNil(ChallengeRules.code(from: "walkscape://challenge/AB0K1Z"))
    }

    func testStepsToNextPlace() {
        func line(_ name: String, _ steps: Int, rank: Int, me: Bool = false) -> ChallengeStanding {
            ChallengeStanding(userID: UserID(name), username: name, avatarID: "a", rank: rank, steps: steps, meters: steps,
                              todaySteps: 0, estimated: false, updatedAt: nil, isMe: me, isOwner: false)
        }
        XCTAssertEqual([line("a", 12000, rank: 1), line("me", 9000, rank: 2, me: true)].stepsToNextPlace, 3001)
        XCTAssertNil([line("me", 12000, rank: 1, me: true), line("b", 9000, rank: 2)].stepsToNextPlace, "the leader has nobody to catch")
        XCTAssertEqual([line("a", 9000, rank: 1), line("me", 9000, rank: 1, me: true)].stepsToNextPlace, 1, "one step breaks a tie")
    }

    func testServerErrorsBecomeMessages() {
        XCTAssertEqual(ChallengeError(serverMessage: "challenge_limit"), .limitReached)
        XCTAssertEqual(ChallengeError(serverMessage: "invalid_challenge_start"), .invalidDates)
        XCTAssertEqual(ChallengeError(serverMessage: "invalid_challenge_dates"), .invalidDates)
        XCTAssertEqual(ChallengeError(serverMessage: "not_challenge_owner"), .notOwner)
        XCTAssertEqual(ChallengeError(serverMessage: "insufficient_coins"), .insufficientCoins)
        XCTAssertEqual(ChallengeError(serverMessage: "not_friends"), .notFriends)
        XCTAssertEqual(ChallengeError(serverMessage: "boom"), .network("boom"))
    }

    func testStandingsPlaceMembersOnTheTrailByDistance() {
        let mine = ChallengeStanding(userID: UserID("me"), username: "me", avatarID: "a", rank: 1, steps: 20000, meters: 14000,
                                     todaySteps: 5000, estimated: false, updatedAt: nil, isMe: true, isOwner: true)
        XCTAssertEqual(mine.trackParticipant.distanceMeters, 14000)
        XCTAssertTrue(mine.trackParticipant.isCurrentUser)
    }

    func testFriendStatusesMatchTheServer() {
        XCTAssertEqual(FriendChallengeStatus(rawValue: "invited"), .invited)
        XCTAssertEqual(FriendChallengeStatus(rawValue: "pending")?.label, "Waiting for approval")
        XCTAssertEqual(FriendChallengeStatus(rawValue: "active")?.label, "Joined")
        XCTAssertNil(FriendChallengeStatus(rawValue: "none"))
    }
}
