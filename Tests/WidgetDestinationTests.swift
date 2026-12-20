import XCTest

final class WidgetDestinationTests: XCTestCase {
    func testWidgetAndHistoryLinkOpenDifferentViews() {
        XCTAssertEqual(WidgetDestination.panel.url.absoluteString, "diskspace-widget://show")
        XCTAssertEqual(WidgetDestination.history.url.absoluteString, "diskspace-widget://history")
        XCTAssertEqual(WidgetDestination(url: WidgetDestination.panel.url), .panel)
        XCTAssertEqual(WidgetDestination(url: WidgetDestination.history.url), .history)
    }

    func testIgnoresUnrelatedURLs() throws {
        for value in ["https://history", "diskspace-widget://other", "diskspace-widget:/history"] {
            XCTAssertNil(WidgetDestination(url: try XCTUnwrap(URL(string: value))))
        }
    }
}
