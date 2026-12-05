import ObjectiveC
import XCTest

/// Real simultaneous fingers for UI tests. XCUITest's public API drives one finger at a time, so this builds one event with a path per
/// finger through XCUIAutomation's synthesizer (looked up by name; it is not public API).
enum MultiTouch {
    /// Fingers all land together at the start. The synthesizer cannot hold a finger back: a path that lands later than the earliest one also
    /// touches down for about a millisecond at the start of the event, which the app rightly counts as another finger.
    struct Finger {
        var down: CGPoint
        /// Where the finger goes, and when (seconds from the start of the event).
        var moves: [(to: CGPoint, at: TimeInterval)] = []
        var lift: TimeInterval
    }

    private typealias InitPath = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> AnyObject
    private typealias MovePath = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Void
    private typealias LiftPath = @convention(c) (AnyObject, Selector, TimeInterval) -> Void
    private typealias InitRecord = @convention(c) (AnyObject, Selector, NSString, Int) -> AnyObject
    private typealias AddPath = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private typealias Synthesize = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (Bool, NSError?) -> Void) -> Void

    private static func imp<T>(_ type: AnyClass, _ name: String, as _: T.Type) throws -> (Selector, T) {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(type, selector) else { throw XCTSkip("XCUIAutomation no longer has \(name)") }
        return (selector, unsafeBitCast(method_getImplementation(method), to: T.self))
    }

    /// Plays the fingers together and returns when the last one has lifted. `whileHeld` runs on the test thread right after the event starts, so
    /// a test can look at the screen with the fingers down (an element query from another thread crashes xcodebuild).
    static func play(_ fingers: [Finger], whileHeld: () -> Void = {}) throws {
        guard let pathClass = NSClassFromString("XCPointerEventPath"), let recordClass = NSClassFromString("XCSynthesizedEventRecord"),
              let device = XCUIDevice.shared.value(forKey: "eventSynthesizer") as? NSObject
        else { throw XCTSkip("XCUIAutomation no longer exposes its event synthesizer") }
        let (initRecordSel, initRecord) = try imp(recordClass, "initWithName:interfaceOrientation:", as: InitRecord.self)
        let (addSel, add) = try imp(recordClass, "addPointerEventPath:", as: AddPath.self)
        let (initPathSel, initPath) = try imp(pathClass, "initForTouchAtPoint:offset:", as: InitPath.self)
        let (moveSel, move) = try imp(pathClass, "moveToPoint:atOffset:", as: MovePath.self)
        let (liftSel, lift) = try imp(pathClass, "liftUpAtOffset:", as: LiftPath.self)
        let (synthSel, synthesize) = try imp(type(of: device), "synthesizeEvent:completion:", as: Synthesize.self)

        let record = initRecord(recordClass.alloc() as AnyObject, initRecordSel, "two fingers", 1)
        for finger in fingers {
            let path = initPath(pathClass.alloc() as AnyObject, initPathSel, finger.down, 0)
            for step in finger.moves { move(path, moveSel, step.to, step.at) }
            lift(path, liftSel, finger.lift)
            add(record, addSel, path)
        }
        let done = XCTestExpectation(description: "synthesized")
        var failure: NSError?
        synthesize(device, synthSel, record) { ok, error in
            if !ok { failure = error ?? NSError(domain: "MultiTouch", code: 1) }
            done.fulfill()
        }
        whileHeld()
        XCTWaiter().wait(for: [done], timeout: (fingers.map(\.lift).max() ?? 0) + 10)
        if let failure { throw failure }
    }
}
