import XCTest
@testable import WalkscapeDomain

final class ContentFilterTests: XCTestCase {
    // Same cases as supabase/tests/99_reports_and_name_filter.sql.
    func testCatchesOffensiveWords() {
        XCTAssertTrue(ContentFilter.containsOffensiveWords("big_fuck_walker"))
        XCTAssertTrue(ContentFilter.containsOffensiveWords("Sh1t Walkers"))
        XCTAssertTrue(ContentFilter.containsOffensiveWords("the ass crew"))
        XCTAssertTrue(ContentFilter.containsOffensiveWords("KILL YOURSELF"))
    }

    func testLeavesOrdinaryNamesAlone() {
        XCTAssertFalse(ContentFilter.containsOffensiveWords("class of 2026"))
        XCTAssertFalse(ContentFilter.containsOffensiveWords("pedometer pals"))
        XCTAssertFalse(ContentFilter.containsOffensiveWords("Office Step-Off"))
        XCTAssertFalse(ContentFilter.containsOffensiveWords("Fit4Less Windsor"))
        XCTAssertFalse(ContentFilter.containsOffensiveWords(""))
        XCTAssertTrue(ContentFilter.isAllowed("Morning Walkers", "We walk before work."))
        XCTAssertFalse(ContentFilter.isAllowed("Morning Walkers", "no bitches allowed"))
    }

    func testMockRecordsReports() async throws {
        let repository = MockFriendRepository()
        try await repository.report(.player(UserID(rawValue: "u1"), name: "rude_name"), reason: .offensiveName)
        let reports = await repository.reports
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(reports.first?.target.kind, .user)
        XCTAssertEqual(reports.first?.reason, .offensiveName)
    }
}
