import XCTest
@testable import WalkscapeDomain

final class ChallengeTests: XCTestCase {
    private func challenge(start: LocalDay, weeks: Int) -> StepChallenge {
        StepChallenge(id: "c", name: "Office Steps", joinCode: "AB3K9Z", start: start,
                      end: ChallengeRules.endDay(start: start, weeks: weeks), weeks: weeks, memberCount: 3,
                      pendingCount: 0, isOwner: true, status: .active)
    }

    func testCostAndChargeKeyMatchTheServer() {
        XCTAssertEqual(CreationCosts.challenge, 25)
        let request = UUID(uuidString: "0A1B2C3D-0000-4000-8000-00000000ABCD")!
        XCTAssertEqual(CreationCosts.chargeKey(.challenge, requestID: request), "challenge-0a1b2c3d-0000-4000-8000-00000000abcd")
    }

    func testChallengesRunWholeWeeks() {
        let start = LocalDay(year: 2026, month: 11, day: 30)
        XCTAssertEqual(ChallengeRules.endDay(start: start, weeks: 1), LocalDay(year: 2026, month: 12, day: 6))
        XCTAssertEqual(ChallengeRules.endDay(start: start, weeks: 4), LocalDay(year: 2026, month: 12, day: 27))
        XCTAssertEqual(challenge(start: start, weeks: 2).totalDays, 14)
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

    func testStartChoices() {
        // Saturday 28 November 2026: today, tomorrow (Sunday), then Mondays 30 Nov and 7 Dec.
        let saturday = LocalDay(year: 2026, month: 11, day: 28)
        XCTAssertEqual(ChallengeRules.startChoices(today: saturday), [
            saturday, LocalDay(year: 2026, month: 11, day: 29),
            LocalDay(year: 2026, month: 11, day: 30), LocalDay(year: 2026, month: 12, day: 7),
        ])
        // On a Sunday, tomorrow is the next Monday: no duplicate.
        let sunday = LocalDay(year: 2026, month: 11, day: 29)
        XCTAssertEqual(ChallengeRules.startChoices(today: sunday), [
            sunday, LocalDay(year: 2026, month: 11, day: 30), LocalDay(year: 2026, month: 12, day: 7),
        ])
        for day in ChallengeRules.startChoices(today: saturday) {
            XCTAssertLessThanOrEqual(saturday.days(until: day), ChallengeRules.latestStartOffset, "the server allows two weeks")
        }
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
        XCTAssertEqual(ChallengeError(serverMessage: "not_challenge_owner"), .notOwner)
        XCTAssertEqual(ChallengeError(serverMessage: "insufficient_coins"), .insufficientCoins)
        XCTAssertEqual(ChallengeError(serverMessage: "boom"), .network("boom"))
    }

    func testStandingsPlaceMembersOnTheTrailByDistance() {
        let mine = ChallengeStanding(userID: UserID("me"), username: "me", avatarID: "a", rank: 1, steps: 20000, meters: 14000,
                                     todaySteps: 5000, estimated: false, updatedAt: nil, isMe: true, isOwner: true)
        XCTAssertEqual(mine.trackParticipant.distanceMeters, 14000)
        XCTAssertTrue(mine.trackParticipant.isCurrentUser)
    }
}
