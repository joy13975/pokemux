import XCTest
@testable import Pokemux

/// Saved data that cannot be read or written keeps the app running, tells the user, and loses nothing (navigation.md NAV-87b).
@MainActor
final class SavedDataTests: XCTestCase {
    private let key = "saved-data-tests"
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "SavedDataTests")!
        defaults.removePersistentDomain(forName: "SavedDataTests")
    }

    private func store() -> SavedData<[String: Double]> { SavedData(key: key, name: "test data", defaults: defaults) }

    func testUnreadableBytesAreKeptUnderAnotherKeyAndTheOwnerStartsEmpty() {
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: key)
        let loaded = store().load()
        XCTAssertNil(loaded.value)
        XCTAssertNotNil(loaded.problem)
        XCTAssertEqual(defaults.data(forKey: SavedData<[String: Double]>.asideKey(key)), garbage)
        XCTAssertNil(defaults.data(forKey: key), "the next launch must not trip over the same bytes")
    }

    func testNothingSavedIsNotAProblem() {
        let loaded = store().load()
        XCTAssertNil(loaded.value)
        XCTAssertNil(loaded.problem)
    }

    func testAValueThatCannotBeEncodedIsReportedOnceAndLeavesTheLastGoodSaveInPlace() {
        var problems = [String]()
        var saved = store()
        saved.onProblem = { problems.append($0) }
        saved.save(["a": 1])
        let good = defaults.data(forKey: key)
        saved.save(["a": .nan])
        saved.save(["a": .nan])
        XCTAssertEqual(problems.count, 1, "a draft saved on every keystroke must not toast on every keystroke")
        XCTAssertEqual(defaults.data(forKey: key), good)
        saved.save(["a": 2])
        saved.save(["a": .nan])
        XCTAssertEqual(problems.count, 2, "a failure after a save that worked is a new failure")
    }
}

/// Launching over unreadable saved data shows what was lost, in the toast history too.
@MainActor
final class SavedDataLaunchTests: XCTestCase {
    private let keys = [Scratchpad.defaultsKey, Customizations.defaultsKey]

    func testTheAppLaunchesOverUnreadableDraftsAndCustomizationsAndToastsBoth() {
        let defaults = UserDefaults.empty(#function)
        for key in keys { defaults.set(Data("not json".utf8), forKey: key) }
        let model = AppModel(defaults: defaults)
        XCTAssertEqual(model.toastHistory.count, 2)
        XCTAssertEqual(model.scratchpad.text, "")
        XCTAssertEqual(model.settings.record, Customizations())
        for key in keys { XCTAssertNotNil(defaults.data(forKey: SavedData<Customizations>.asideKey(key))) }
    }
}

extension UserDefaults {
    /// A store of the test's own, emptied: the app's real one outlives a reinstall on the simulator, so a UI test would inherit it.
    static func empty(_ name: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
