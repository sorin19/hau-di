import XCTest
@testable import HauDiCore

/// Where a text waits when the user has left its field (the rule TextInserter applies through Accessibility).
final class AwayInsertionTests: XCTestCase {
    func testWaitsForTheExactField() {
        // Back in the same tab: the field from the start has the focus.
        XCTAssertTrue(AwayInsertion.isBack(ReturnFocus(appInFront: true, inSameField: true)))
        // Another tab of the same app: the field still exists, but the focus is elsewhere.
        XCTAssertFalse(AwayInsertion.isBack(ReturnFocus(appInFront: true, inSameField: false, sameWindowTitle: true,
                                                        focusedAcceptsText: true)))
        // Another app in front.
        XCTAssertFalse(AwayInsertion.isBack(ReturnFocus(appInFront: false, inSameField: true)))
    }

    func testARebuiltFieldFallsBackToTheTab() {
        // A browser that rebuilt the page: the same tab (window title) with a text field in focus is enough.
        let rebuilt = ReturnFocus(appInFront: true, inSameField: false, fieldStillExists: false, sameWindowTitle: true,
                                  focusedAcceptsText: true)
        XCTAssertTrue(AwayInsertion.isBack(rebuilt))
        var otherTab = rebuilt
        otherTab.sameWindowTitle = false
        XCTAssertFalse(AwayInsertion.isBack(otherTab))
        var notAField = rebuilt
        notAField.focusedAcceptsText = false
        XCTAssertFalse(AwayInsertion.isBack(notAField), "the focus on a button or on the page: keep waiting")
        var password = rebuilt
        password.focusedIsSecure = true
        XCTAssertFalse(AwayInsertion.isBack(password), "never into a password field")
    }

    func testWithoutAFieldTheWindowThenTheApp() {
        XCTAssertTrue(AwayInsertion.isBack(ReturnFocus(appInFront: true, inSameWindow: true)))
        XCTAssertTrue(AwayInsertion.isBack(ReturnFocus(appInFront: true, inSameWindow: false, sameWindowTitle: true)))
        XCTAssertFalse(AwayInsertion.isBack(ReturnFocus(appInFront: true, inSameWindow: false)))
        XCTAssertTrue(AwayInsertion.isBack(ReturnFocus(appInFront: true)))
        XCTAssertFalse(AwayInsertion.isBack(ReturnFocus(appInFront: true, focusedIsSecure: true)))
    }

    func testTheSetting() {
        XCTAssertEqual(AwayInsertion.allCases, [.waitForReturn, .goBack], "waiting first: the default")
        XCTAssertEqual(AwayInsertion(rawValue: "goBack"), .goBack, "the saved value stays readable")
        XCTAssertEqual(AwayInsertion.maxWaitText, "10 minutes")
    }
}
