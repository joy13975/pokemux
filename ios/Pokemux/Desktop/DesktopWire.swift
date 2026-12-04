import Foundation

/// One input record the relay engine applies to the Mac (the `screen-relay/protocol` module defines the wire format; desktop.md).
enum DesktopInput: Equatable {
    case keyDown(Int), keyUp(Int)
    case pointerMove(x: Double, y: Double)
    case buttonDown(button: Int, x: Double, y: Double), buttonUp(button: Int, x: Double, y: Double)
    case wheel(horizontal: Bool, delta: Int, x: Double, y: Double)
    case releaseAll
    case text(UInt32)
}

struct DesktopFrame: Equatable {
    let generation: UInt32, sequence: UInt32
    let keyframe: Bool
    let width: Int, height: Int
    let timestamp: UInt64
    let picture: Data
}

enum DesktopMessage: Equatable {
    case frame(DesktopFrame)
    case cursor, controlReady, inputResponse, clipboard
}

/// The text of a failure is what the Desktop screen shows as its status (desktop.md DESK-9).
struct DesktopError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum DesktopWire {
    static let maxBytesInFlight = 8_388_608
    private static let magic: UInt32 = 0x4e53_4c31, version: UInt8 = 1, headerSize = 20, inputSize = 16
    private enum MessageType: UInt8 { case frame = 1, ack, input, controlReady, inputResponse, cursor, clipboard }

    // MARK: Encoding

    static func encode(_ input: DesktopInput, generation: UInt32, sequence: UInt32 = 0) throws -> Data {
        var data = header(.input, generation: generation, sequence: sequence, size: inputSize)
        data.append(try record(input))
        return data
    }

    static func ack(generation: UInt32, sequence: UInt32, waitMilliseconds: Double) -> Data {
        var data = header(.ack, generation: generation, sequence: sequence, size: 4)
        let micros = waitMilliseconds.isFinite ? UInt32(min(4_294_967_295, max(0, (waitMilliseconds * 1000).rounded()))) : 0
        data.append(bigEndian: micros)
        return data
    }

    private static func header(_ type: MessageType, generation: UInt32, sequence: UInt32, size: Int) -> Data {
        var data = Data()
        data.append(bigEndian: magic)
        data.append(contentsOf: [version, type.rawValue, 0, 0])
        data.append(bigEndian: generation)
        data.append(bigEndian: sequence)
        data.append(bigEndian: UInt32(size))
        return data
    }

    private static func coordinate(_ value: Double) throws -> UInt16 {
        guard value.isFinite, (0...1).contains(value) else { throw DesktopError("Invalid pointer position") }
        return UInt16((value * 65535).rounded())
    }

    private static func record(_ input: DesktopInput) throws -> Data {
        var kind: UInt8, code: UInt16 = 0, value: Int32 = 0, x: UInt16 = 0, y: UInt16 = 0
        switch input {
        case .keyDown(let key), .keyUp(let key):
            guard (0...231).contains(key) else { throw DesktopError("Invalid key") }
            if case .keyDown = input { kind = 1 } else { kind = 2 }
            code = UInt16(key)
        case .pointerMove(let px, let py):
            kind = 3; x = try coordinate(px); y = try coordinate(py)
        case .buttonDown(let button, let px, let py), .buttonUp(let button, let px, let py):
            guard (1...3).contains(button) else { throw DesktopError("Invalid button") }
            if case .buttonDown = input { kind = 4 } else { kind = 5 }
            code = UInt16(button); x = try coordinate(px); y = try coordinate(py)
        case .wheel(let horizontal, let delta, let px, let py):
            guard (-1200...1200).contains(delta), delta % 120 == 0 else { throw DesktopError("Invalid wheel delta") }
            kind = 6; code = horizontal ? 1 : 0; value = Int32(delta); x = try coordinate(px); y = try coordinate(py)
        case .releaseAll:
            kind = 7
        case .text(let scalar):
            guard (1...0x10FFFF).contains(scalar), !(0xD800...0xDFFF).contains(scalar) else { throw DesktopError("Invalid Unicode scalar") }
            kind = 8; value = Int32(scalar)
        }
        var data = Data([kind, 0])
        data.append(bigEndian: code)
        data.append(bigEndian: UInt32(bitPattern: value))
        data.append(bigEndian: x)
        data.append(bigEndian: y)
        data.append(contentsOf: [0, 0, 0, 0])
        return data
    }

    // MARK: Parsing

    static func parse(_ data: Data) throws -> DesktopMessage {
        let bytes = [UInt8](data)
        guard bytes.count >= headerSize, bytes.count <= headerSize + 12 + maxBytesInFlight else { throw DesktopError("Invalid message length") }
        func u16(_ at: Int) -> Int { Int(bytes[at]) << 8 | Int(bytes[at + 1]) }
        func u32(_ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 << 8 | UInt32(bytes[at + $1]) } }
        let kind = MessageType(rawValue: bytes[5]), flags = u16(6), generation = u32(8), sequence = u32(12), size = Int(u32(16))
        guard u32(0) == magic, bytes[4] == version, let kind, flags <= (kind == .frame ? 1 : 0), generation != 0, size == bytes.count - headerSize else {
            throw DesktopError("Invalid message envelope")
        }
        let body = headerSize
        switch kind {
        case .frame:
            guard size >= 13, sequence != 0 else { throw DesktopError("Invalid frame header") }
            let width = u16(body), height = u16(body + 2), timestamp = (0..<8).reduce(UInt64(0)) { $0 << 8 | UInt64(bytes[body + 4 + $1]) }
            guard width != 0, height != 0, timestamp <= (1 << 53) - 1 else { throw DesktopError("Invalid frame header") }
            return .frame(DesktopFrame(generation: generation, sequence: sequence, keyframe: flags == 1, width: width, height: height, timestamp: timestamp, picture: data.suffix(from: data.startIndex + body + 12)))
        case .cursor:
            guard size >= 8, sequence == 0 else { throw DesktopError("Invalid cursor envelope") }
            let width = u16(body), height = u16(body + 2), hotX = u16(body + 4), hotY = u16(body + 6)
            let hotValid = width != 0 && height != 0 ? hotX < width && hotY < height : width == 0 && height == 0 && hotX == 0 && hotY == 0
            guard width <= 256, height <= 256, size == 8 + width * height * 4, hotValid else { throw DesktopError("Invalid cursor image") }
            return .cursor
        case .controlReady:
            guard size == 4, sequence == 0, u16(body) != 0, u16(body + 2) != 0 else { throw DesktopError("Invalid ready message") }
            return .controlReady
        case .inputResponse:
            guard size == 1, sequence != 0, bytes[body] <= 2 else { throw DesktopError("Invalid input response") }
            return .inputResponse
        case .clipboard:
            guard size == 0, sequence == 0 else { throw DesktopError("Invalid clipboard notice") }
            return .clipboard
        case .ack, .input:
            throw DesktopError("Invalid message type")
        }
    }

    // MARK: Keys

    private static let modifierKeys: [String: Int] = ["ctrl": 224, "control": 224, "shift": 225, "alt": 226, "super": 227, "meta": 227, "cmd": 227, "win": 227]
    private static let shiftKey = 225

    private static let hidKeys: [String: Int] = {
        var keys: [String: Int] = [:]
        func assign(_ first: Int, _ names: [String]) { for (index, name) in names.enumerated() { keys[name] = first + index } }
        assign(4, (0..<26).map { "Key" + String(UnicodeScalar(UInt8(65 + $0))) })
        assign(30, "Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0".split(separator: " ").map(String.init))
        assign(40, "Enter Escape Backspace Tab Space Minus Equal BracketLeft BracketRight Backslash".split(separator: " ").map(String.init))
        assign(51, "Semicolon Quote Backquote Comma Period Slash CapsLock".split(separator: " ").map(String.init))
        assign(58, (1...12).map { "F\($0)" })
        assign(70, "PrintScreen ScrollLock Pause Insert Home PageUp Delete End PageDown ArrowRight ArrowLeft ArrowDown ArrowUp NumLock".split(separator: " ").map(String.init))
        assign(84, "NumpadDivide NumpadMultiply NumpadSubtract NumpadAdd NumpadEnter Numpad1 Numpad2 Numpad3 Numpad4 Numpad5 Numpad6 Numpad7 Numpad8 Numpad9 Numpad0 NumpadDecimal".split(separator: " ").map(String.init))
        keys["IntlBackslash"] = 100; keys["ContextMenu"] = 101
        assign(104, (13...24).map { "F\($0)" })
        assign(224, "ControlLeft ShiftLeft AltLeft MetaLeft ControlRight ShiftRight AltRight MetaRight".split(separator: " ").map(String.init))
        return keys
    }()

    private static let namedKeys: [String: Int] = {
        var keys = Dictionary(uniqueKeysWithValues: hidKeys.filter { !$0.key.hasPrefix("Key") && !$0.key.hasPrefix("Digit") }.map { ($0.key.lowercased(), $0.value) })
        keys.merge(["return": 40, "esc": 41, "right": 79, "left": 80, "down": 81, "up": 82, "menu": 101]) { _, new in new }
        return keys
    }()

    private static let letters = Array("abcdefghijklmnopqrstuvwxyz1234567890"), punctuation = Array("-=[]\\"), punctuationTail = Array(";'`,./")
    private static let shifted = Array("!@#$%^&*()_+{}|:\"~<>?"), unshifted = Array("1234567890-=[]\\;'`,./")

    /// A key or chord such as "Ctrl+c" as the key events the engine takes: modifiers down, the key down, then all up in reverse.
    static func chord(_ spec: String) throws -> [DesktopInput] {
        let characters = Array(spec)
        let plusKey = spec == "+" || spec.hasSuffix("++")
        let split = plusKey ? characters.count - 2 : (characters.lastIndex(of: "+").map { $0 } ?? -1)
        guard !spec.isEmpty, !(split == 0 && spec != "+") else { throw DesktopError("Invalid key combo") }
        let held = split > 0 ? String(characters[..<split]).split(separator: "+", omittingEmptySubsequences: false).map(String.init) : []
        let key = plusKey ? "+" : String(characters[(split + 1)...])
        var modifiers: [Int] = []
        for name in held {
            guard let code = modifierKeys[name.lowercased()] else { throw DesktopError("Invalid key combo \"\(spec)\"") }
            if !modifiers.contains(code) { modifiers.append(code) }
        }
        let lower = key.lowercased()
        var code = namedKeys[lower] ?? modifierKeys[lower]
        if code == nil, key.utf16.count == 1, let character = key.first {
            let shiftedIndex = shifted.firstIndex(of: character)
            let plain = shiftedIndex.map { unshifted[$0] } ?? Character(lower)
            if let index = letters.firstIndex(of: plain) { code = index + 4 }
            else if let index = punctuation.firstIndex(of: plain) { code = index + 45 }
            else if let index = punctuationTail.firstIndex(of: plain) { code = index + 51 }
            else { code = ["\n": 40, "\t": 43, " ": 44][plain] }
            if (shiftedIndex != nil || ("A"..."Z").contains(character)) && !modifiers.contains(shiftKey) { modifiers.append(shiftKey) }
        }
        guard let code, !key.isEmpty else { throw DesktopError("Unknown key \"\(key)\"") }
        let keys = modifiers.filter { $0 != code } + [code]
        return keys.map { DesktopInput.keyDown($0) } + keys.reversed().map { DesktopInput.keyUp($0) }
    }

    static func text(_ text: String) throws -> [DesktopInput] {
        try text.unicodeScalars.map {
            guard $0.value != 0 else { throw DesktopError("Invalid Unicode scalar") }
            return .text($0.value)
        }
    }
}

/// An H.264 picture in Annex B form (start codes), split into NAL units so a decoder can be given length-prefixed units instead.
struct H264Picture {
    let units: [Data]

    init(annexB data: Data) throws {
        let bytes = [UInt8](data)
        var starts: [(unit: Int, code: Int)] = []
        var index = 0
        while index + 2 < bytes.count {
            if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 { starts.append((index + 3, index)); index += 3 } else { index += 1 }
        }
        units = starts.enumerated().map { offset, start in
            var end = offset + 1 < starts.count ? starts[offset + 1].code : bytes.count
            while end > start.unit, offset + 1 < starts.count, bytes[end - 1] == 0 { end -= 1 }
            return Data(bytes[start.unit..<end])
        }
        guard !units.isEmpty else { throw DesktopError("Desktop picture has no data") }
    }

    private func first(ofType type: UInt8) -> Data? { units.first { ($0.first ?? 0) & 31 == type } }
    var sps: Data? { first(ofType: 7) }
    var pps: Data? { first(ofType: 8) }

    func parameterSets() throws -> (sps: Data, pps: Data) {
        guard let sps else { throw DesktopError("Keyframe is missing SPS") }
        guard let pps else { throw DesktopError("Keyframe is missing PPS") }
        return (sps, pps)
    }

    var lengthPrefixed: Data {
        units.reduce(into: Data()) { $0.append(bigEndian: UInt32($1.count)); $0.append($1) }
    }
}

extension Data {
    fileprivate mutating func append<T: FixedWidthInteger>(bigEndian value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
