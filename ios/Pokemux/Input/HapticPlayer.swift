import CoreHaptics
import os

/// Plays `SwipeHaptics` events on the phone's haptic engine: a light tap at the tab gate, a double tap (heavier) at the sidebar gate,
/// and a continuous buzz whose strength follows the ramp between them. A device with no haptic engine (the simulator) plays nothing.
@MainActor final class HapticPlayer {
    private static let log = Logger(subsystem: "dev.joy13975.pokemux", category: "haptics")
    private var engine: CHHapticEngine?
    private var ramp: CHHapticAdvancedPatternPlayer?

    func play(_ events: [SwipeHaptics.Event]) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        for event in events {
            do {
                switch event {
                case .tabGate: try tap([(0, 0.6, 0.5)])
                case .drawerGate: try tap([(0, 1, 1), (0.07, 1, 0.7)])
                case .ramp(let strength): try setRamp(strength)
                case .stop: try stopRamp()
                }
            } catch {
                Self.log.error("haptic \(String(describing: event)) failed: \(error.localizedDescription)")
            }
        }
    }

    private func running() throws -> CHHapticEngine {
        if let engine { return engine }
        let made = try CHHapticEngine()
        made.isAutoShutdownEnabled = true
        made.resetHandler = { [weak self] in Task { @MainActor in self?.engine = nil; self?.ramp = nil } }
        made.stoppedHandler = { [weak self] _ in Task { @MainActor in self?.engine = nil; self?.ramp = nil } }
        try made.start()
        engine = made
        return made
    }

    private func tap(_ taps: [(time: TimeInterval, intensity: Float, sharpness: Float)]) throws {
        let events = taps.map { CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: $0.intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: $0.sharpness)], relativeTime: $0.time) }
        try running().makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
    }

    /// The buzz starts at the first strength it is given and is retuned in place after that.
    private func setRamp(_ strength: CGFloat) throws {
        let value = Float(strength)
        if let ramp {
            try ramp.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: value, relativeTime: 0)], atTime: CHHapticTimeImmediate)
            return
        }
        let buzz = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.3)], relativeTime: 0, duration: 30)
        let player = try running().makeAdvancedPlayer(with: CHHapticPattern(events: [buzz], parameters: []))
        try player.start(atTime: CHHapticTimeImmediate)
        try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: value, relativeTime: 0)], atTime: CHHapticTimeImmediate)
        ramp = player
    }

    private func stopRamp() throws {
        defer { ramp = nil }
        try ramp?.stop(atTime: CHHapticTimeImmediate)
    }
}
