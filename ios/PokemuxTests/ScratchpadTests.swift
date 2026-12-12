import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Pokemux

/// The web client's Scratchpad history rules (scratchpad.md SCRATCH-69 to SCRATCH-73).
final class ScratchpadHistoryTests: XCTestCase {
    func testANewDeviceStartsWithOneEmptyDraft() {
        XCTAssertEqual(ScratchpadHistory(), ScratchpadHistory(entries: [""], index: 0))
    }

    func testSendingTheDraftKeepsItAndOpensAFreshOneAndOnlyTenRemain() {
        var history = ScratchpadHistory()
        for n in 1...12 { history.recordSend("m\(n)", from: history.index, draft: "") }
        XCTAssertEqual(history.entries, ["m4", "m5", "m6", "m7", "m8", "m9", "m10", "m11", "m12", ""])
        XCTAssertEqual(history.index, 9)
    }

    func testSendingAnOlderEntryAppendsItAndLeavesTheOlderEntryInPlace() {
        var history = ScratchpadHistory(entries: ["a", "b", "draft"], index: 0)
        history.recordSend("a2", from: 0, draft: "typed meanwhile")
        XCTAssertEqual(history, ScratchpadHistory(entries: ["a", "b", "draft", "a2", "typed meanwhile"], index: 4))
    }

    func testBrowsingSavesTheEditorTextIntoTheEntryItLeavesAndStopsAtEitherEnd() {
        var history = ScratchpadHistory(entries: ["a", "b", ""], index: 2)
        XCTAssertEqual(history.browse(by: -1, saving: "unsent"), "b")
        XCTAssertEqual(history.entries, ["a", "b", "unsent"])
        XCTAssertEqual(history.browse(by: -1, saving: "b"), "a")
        XCTAssertFalse(history.canBrowse(by: -1))
        XCTAssertTrue(history.canBrowse(by: 1))
    }

    func testHistoryRoundTripsThroughTheWebClientsJSONShape() throws {
        let history = ScratchpadHistory(entries: ["x", ""], index: 1)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(history)) as? [String: Any]
        XCTAssertEqual(json?["entries"] as? [String], ["x", ""])
        XCTAssertEqual(json?["index"] as? Int, 1)
    }
}

/// The Scratchpad's attachments: images held as thumbnails until Send (scratchpad.md SCRATCH-77a to SCRATCH-77f).
@MainActor
final class ScratchpadAttachmentTests: XCTestCase {
    private final class Target: InputTarget {
        var connected = true
        var onKeyDelivered: ((String) -> Void)?
        var delivered = [TerminalSession.Input]()
        var succeeds = true
        var refuseEnter = false
        func send(_ input: TerminalSession.Input) {}
        func deliver(_ inputs: [TerminalSession.Input]) async -> Bool { delivered.append(contentsOf: inputs); return succeeds && !(refuseEnter && inputs.contains(.key("Enter"))) }
        func toggleZoom() {}
    }

    private func png(_ shade: CGFloat) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor(white: shade, alpha: 1).setFill(); context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    private func scratchpad(attaching shades: [CGFloat] = []) -> (Scratchpad, [UUID]) {
        UserDefaults.standard.removeObject(forKey: Scratchpad.defaultsKey)
        let scratchpad = Scratchpad()
        for shade in shades { XCTAssertTrue(scratchpad.attach(png(shade))) }
        return (scratchpad, scratchpad.attachments.map(\.id))
    }

    func testAttachmentsKeepTheOrderTheyWereAddedInAndRemoveByIdentity() {
        let (pad, ids) = scratchpad(attaching: [0.1, 0.5, 0.9])
        XCTAssertEqual(ids.count, 3)
        pad.remove(ids[1])
        XCTAssertEqual(pad.attachments.map(\.id), [ids[0], ids[2]])
    }

    func testMovingAnAttachmentPutsItBeforeAnotherOrAtTheEnd() {
        let (pad, ids) = scratchpad(attaching: [0.1, 0.5, 0.9])
        pad.move(ids[2], before: ids[0])
        XCTAssertEqual(pad.attachments.map(\.id), [ids[2], ids[0], ids[1]])
        pad.move(ids[2], before: nil)
        XCTAssertEqual(pad.attachments.map(\.id), [ids[0], ids[1], ids[2]])
        pad.move(ids[1], before: ids[1])
        XCTAssertEqual(pad.attachments.map(\.id), [ids[0], ids[1], ids[2]], "dropping on itself changes nothing")
    }

    func testBytesThatAreNotAnImageAreRefused() {
        let (pad, _) = scratchpad()
        XCTAssertFalse(pad.attach(Data("not an image".utf8)))
        XCTAssertTrue(pad.attachments.isEmpty)
    }

    func testAThumbnailKeepsEnoughPixelsToStaySharpWhenCroppedToTheTile() throws {
        let (pad, _) = scratchpad()
        let screenshot = UIGraphicsImageRenderer(size: CGSize(width: 1206, height: 2622)).pngData { context in
            UIColor.darkGray.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1206, height: 2622))
        }
        XCTAssertTrue(pad.attach(screenshot))
        let thumbnail = try XCTUnwrap(pad.attachments.first?.thumbnail)
        let pixels = CGSize(width: thumbnail.size.width * thumbnail.scale, height: thumbnail.size.height * thumbnail.scale)
        XCTAssertEqual(min(pixels.width, pixels.height), Scratchpad.thumbnailShortSide, accuracy: 1, "the tile shows the middle of the image at 4 pixels per point")
        XCTAssertEqual(pixels.width / pixels.height, 1206.0 / 2622.0, accuracy: 0.01, "the shape is kept")
        let small = scratchpad(attaching: [0.5]).0.attachments[0].thumbnail
        let original = try XCTUnwrap(UIImage(data: png(0.5)))
        XCTAssertEqual(small.size.width * small.scale, original.size.width * original.scale, "a small image is not enlarged")
    }

    func testAnImageOfATypeTheServerRefusesIsHeldAsPNG() throws {
        let image = try XCTUnwrap(UIImage(data: png(0.4))?.cgImage)
        let tiff = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(tiff, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let (pad, _) = scratchpad()
        XCTAssertTrue(pad.attach(tiff as Data))
        XCTAssertEqual(pad.attachments.first?.type, "image/png")
        XCTAssertEqual(pad.attachments.first?.data.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
    }

    func testTheTypeSentWithAnImageIsTheOneItsBytesHaveWhateverItWasLabelled() throws {
        let jpeg = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.8) { $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) })
        let (pad, _) = scratchpad()
        XCTAssertTrue(pad.attach(jpeg))
        XCTAssertEqual(pad.attachments.first?.type, "image/jpeg", "the server refuses an image whose label differs from its bytes")
        XCTAssertEqual(pad.attachments.first?.data, jpeg)
    }

    func testUnconfirmedEnterDoesNotOfferToPasteTheSameWordsOrImagesAgain() async {
        let target = Target()
        target.refuseEnter = true
        let (pad, _) = scratchpad(attaching: [0.2])
        pad.text = "hello"
        var warning = ""
        pad.onProblem = { warning = $0 }
        let sent = await pad.send(to: target, pressEnter: true, keyboard: KeyboardState())
        XCTAssertFalse(sent)
        XCTAssertTrue(pad.attachments.isEmpty)
        XCTAssertTrue(pad.text.isEmpty)
        XCTAssertTrue(pad.history.entries.contains("hello"))
        XCTAssertTrue(warning.contains("Enter"))
    }

    func testWhenAnImageIsRefusedNeitherTheTextNorEnterGoesAndTheDraftStays() async {
        let target = Target()
        target.succeeds = false
        let (pad, _) = scratchpad(attaching: [0.2, 0.8])
        pad.text = "look at these"
        await pad.send(to: target, pressEnter: true, keyboard: KeyboardState())
        XCTAssertEqual(target.delivered, [.image(png(0.2), type: "image/png"), .image(png(0.8), type: "image/png")])
        XCTAssertEqual(pad.attachments.count, 2)
        XCTAssertEqual(pad.text, "look at these")
    }

    private func pushed(from start: Scratchpad.Size, by extra: CGFloat) -> (size: Scratchpad.Size, height: CGFloat?) {
        let (pad, _) = scratchpad()
        pad.stops = (compact: 62, maximized: 582)
        pad.size = start
        pad.push(by: extra)
        let height = pad.pushedHeight
        pad.finishPush(by: extra, keyboard: KeyboardState())
        XCTAssertNil(pad.pushedHeight, "nothing is held after the release")
        return (pad.size, height)
    }

    func testThePushFromTheStripFollowsTheFingerAndLandsOnTheNearestStep() {
        XCTAssertEqual(pushed(from: .compact, by: 30).height, 32, "the editor shrinks by what the finger went past the strip")
        XCTAssertEqual(pushed(from: .compact, by: 30).size, .compact, "under 40 springs back")
        XCTAssertEqual(pushed(from: .compact, by: 45).size, .stowed)
        XCTAssertEqual(pushed(from: .maximized, by: 30).size, .maximized)
        XCTAssertEqual(pushed(from: .maximized, by: 300).size, .compact, "nearer compact than closed or maximized")
        XCTAssertEqual(pushed(from: .maximized, by: 560).size, .stowed)
        XCTAssertEqual(pushed(from: .maximized, by: 900).height, 0, "never below nothing")
        XCTAssertNil(pushed(from: .stowed, by: 100).height, "a closed Scratchpad has nothing to push")
        XCTAssertEqual(pushed(from: .stowed, by: 100).size, .stowed)
    }

    private func released(from start: Scratchpad.Size, up: CGFloat, height: CGFloat) -> Scratchpad.Size {
        let (pad, _) = scratchpad()
        pad.size = start
        pad.release(up: up, height: height, compact: 62, maximized: 582, keyboard: KeyboardState())
        return pad.size
    }

    func testAPullFromStowedLandsOnTheStepNearestWhereTheFingerStopped() {
        XCTAssertEqual(released(from: .stowed, up: 30, height: 30), .stowed, "under 40 springs back")
        XCTAssertEqual(released(from: .stowed, up: 50, height: 50), .compact)
        XCTAssertEqual(released(from: .stowed, up: 300, height: 300), .compact, "nearer compact than maximized")
        XCTAssertEqual(released(from: .stowed, up: 340, height: 340), .maximized)
        XCTAssertEqual(released(from: .stowed, up: 582, height: 582), .maximized)
    }

    func testPullsFromTheOpenSizesStillMoveOneStep() {
        XCTAssertEqual(released(from: .compact, up: 45, height: 107), .maximized)
        XCTAssertEqual(released(from: .compact, up: 30, height: 92), .compact)
        XCTAssertEqual(released(from: .compact, up: -45, height: 17), .stowed)
        XCTAssertEqual(released(from: .maximized, up: -45, height: 537), .compact)
        XCTAssertEqual(released(from: .maximized, up: -300, height: 282), .compact, "never two steps down")
    }

    func testAnAttachmentAloneCanBeSentButNothingAtAllCannot() {
        let target = Target()
        let (empty, _) = scratchpad()
        XCTAssertFalse(empty.canSend(to: target))
        let (pad, _) = scratchpad(attaching: [0.3])
        XCTAssertTrue(pad.canSend(to: target))
        target.connected = false
        XCTAssertFalse(pad.canSend(to: target))
    }

    func testSendDeliversTheImagesInStripOrderThenTheDraftThenEnterAndClearsThem() async {
        let target = Target()
        let (pad, ids) = scratchpad(attaching: [0.1, 0.9])
        pad.move(ids[1], before: ids[0])
        pad.text = "look at these"
        await pad.send(to: target, pressEnter: true, keyboard: KeyboardState())
        XCTAssertEqual(target.delivered, [.image(png(0.9), type: "image/png"), .image(png(0.1), type: "image/png"), .paste("look at these"), .key("Enter")])
        XCTAssertTrue(pad.attachments.isEmpty)
        XCTAssertEqual(pad.text, "")
    }

    func testSendingAnAttachmentWithNoTextPastesNothingAndLeavesTheHistoryAlone() async {
        let target = Target()
        let (pad, _) = scratchpad(attaching: [0.3])
        let before = pad.history
        await pad.send(to: target, pressEnter: false, keyboard: KeyboardState())
        XCTAssertEqual(target.delivered, [.image(png(0.3), type: "image/png")])
        XCTAssertEqual(pad.history, before)
    }

    func testAFailedSendKeepsTheAttachmentsAndTheDraft() async {
        let target = Target()
        target.succeeds = false
        let (pad, ids) = scratchpad(attaching: [0.3])
        pad.text = "keep me"
        await pad.send(to: target, pressEnter: true, keyboard: KeyboardState())
        XCTAssertEqual(pad.attachments.map(\.id), ids)
        XCTAssertEqual(pad.text, "keep me")
    }
}

/// Each tab has its own draft, history and attachments (scratchpad.md SCRATCH-80 to SCRATCH-82).
@MainActor
final class ScratchpadTabTests: XCTestCase {
    private final class SlowTarget: InputTarget {
        var connected = true
        var onKeyDelivered: ((String) -> Void)?
        var release: CheckedContinuation<Void, Never>?
        var releaseAtOnce = false
        func send(_ input: TerminalSession.Input) {}
        func deliver(_ inputs: [TerminalSession.Input]) async -> Bool { if !releaseAtOnce { await withCheckedContinuation { release = $0 } }; return true }
        func toggleZoom() {}
    }

    private func fresh() -> Scratchpad {
        UserDefaults.standard.removeObject(forKey: Scratchpad.defaultsKey)
        return Scratchpad()
    }

    private func png() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { UIColor.gray.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
    }

    func testEachTabKeepsItsOwnDraft() {
        let pad = fresh()
        pad.show(tab: "a"); pad.text = "alpha"
        pad.show(tab: "b")
        XCTAssertEqual(pad.text, "", "a tab nobody typed in starts empty")
        pad.text = "beta"
        pad.show(tab: "a")
        XCTAssertEqual(pad.text, "alpha")
        pad.show(tab: "b")
        XCTAssertEqual(pad.text, "beta")
    }

    /// Stash keeps the draft as the previous entry without sending it, and leaves the editor empty; Prev scratch brings it back.
    func testStashMovesTheDraftIntoTheHistoryWithoutSendingIt() {
        let pad = fresh()
        pad.show(tab: "a"); pad.text = "for later"
        pad.stash()
        XCTAssertEqual(pad.text, "", "the editor is empty")
        XCTAssertTrue(pad.history.canBrowse(by: -1))
        pad.browse(by: -1)
        XCTAssertEqual(pad.text, "for later", "the stashed draft is the previous entry")
    }

    func testEachTabKeepsItsOwnHistoryAndAttachments() async {
        let pad = fresh()
        let target = SlowTarget(); target.releaseAtOnce = true
        pad.show(tab: "a"); pad.text = "sent in a"
        await pad.send(to: target, pressEnter: false, keyboard: KeyboardState())
        XCTAssertTrue(pad.attach(png()))
        pad.show(tab: "b")
        XCTAssertEqual(pad.history, ScratchpadHistory(), "another tab's history is not browsable here")
        XCTAssertTrue(pad.attachments.isEmpty)
        pad.show(tab: "a")
        XCTAssertEqual(pad.history.entries.first, "sent in a")
        XCTAssertEqual(pad.attachments.count, 1)
    }

    func testDraftsSurviveARestartButAttachmentsDoNot() {
        let pad = fresh()
        pad.show(tab: "a"); pad.text = "alpha"
        XCTAssertTrue(pad.attach(png()))
        pad.show(tab: "b"); pad.text = "beta"
        pad.save()
        let restarted = Scratchpad()
        restarted.show(tab: "a")
        XCTAssertEqual(restarted.text, "alpha")
        XCTAssertTrue(restarted.attachments.isEmpty)
        restarted.show(tab: "b")
        XCTAssertEqual(restarted.text, "beta")
    }

    func testASendThatFinishesAfterASwitchClearsTheTabItWasSentFrom() async {
        let pad = fresh(), target = SlowTarget()
        pad.show(tab: "a"); pad.text = "sent from a"
        XCTAssertTrue(pad.attach(png()))
        let sending = Task { await pad.send(to: target, pressEnter: true, keyboard: KeyboardState()) }
        while target.release == nil { await Task.yield() }
        pad.show(tab: "b"); pad.text = "typed in b"
        target.releaseAtOnce = true
        target.release?.resume()
        await sending.value
        XCTAssertEqual(pad.text, "typed in b", "the tab on screen is untouched")
        pad.show(tab: "a")
        XCTAssertEqual(pad.text, "", "the sent draft is gone from the tab it left")
        XCTAssertTrue(pad.attachments.isEmpty)
        XCTAssertEqual(pad.history.entries.suffix(2).first, "sent from a")
    }
}
