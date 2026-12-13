import XCTest
@testable import Pokemux

/// The toast history keeps the 50 newest toasts with the time each was shown (navigation.md NAV-87a).
@MainActor
final class ToastHistoryTests: XCTestCase {
    func testTheHistoryKeepsTheFiftyNewestToastsNewestFirst() {
        let model = AppModel(defaults: .empty(#function))
        for n in 1...51 { model.toast("toast \(n)") }
        XCTAssertEqual(model.toastHistory.count, 50)
        XCTAssertEqual(model.toastHistory.first?.text, "toast 51")
        XCTAssertEqual(model.toastHistory.last?.text, "toast 2", "the 51st evicts the first")
    }

    func testAToastIsRecordedWithTheTimeItWasShown() {
        let model = AppModel(defaults: .empty(#function))
        let before = Date()
        model.toast("Copied")
        let entry = try! XCTUnwrap(model.toastHistory.first)
        XCTAssertGreaterThanOrEqual(entry.date, before)
        XCTAssertLessThanOrEqual(entry.date, Date())
    }

    func testTheTimeReadsAsClockTimeAndGainsTheDateWhenNotToday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 20, minute: 30))!
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9, minute: 5, second: 3))!
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 23, minute: 59, second: 59))!
        XCTAssertEqual(ToastEntry(text: "", date: today).time(now: now, calendar: calendar), "09:05:03")
        XCTAssertEqual(ToastEntry(text: "", date: yesterday).time(now: now, calendar: calendar), "Dec 6 23:59:59")
    }
}
