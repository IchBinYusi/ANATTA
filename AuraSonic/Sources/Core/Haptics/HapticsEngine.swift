//
//  HapticsEngine.swift
//  AuraSonic
//
//  Authored CoreHaptics vocabulary for AuraSonic's glass-and-light UI, with
//  automatic engine recovery and UIKit feedback-generator fallbacks.
//

import CoreHaptics
import Foundation
import QuartzCore
import UIKit

@MainActor
public final class HapticsEngine {

    /// Global opt-out (e.g. a Settings toggle).
    public var isEnabled = true
    public let supportsCoreHaptics: Bool

    private var engine: CHHapticEngine?
    private var isEngineRunning = false
    private var swellPlayer: CHHapticAdvancedPatternPlayer?
    private var lastSwellUpdate: CFTimeInterval = 0
    private var lastDragTick: CFTimeInterval = 0
    private var lastDragDistance: Float = -1

    // UIKit fallbacks (also used for zero-latency taps on supported hardware).
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selection = UISelectionFeedbackGenerator()
    private let notification = UINotificationFeedbackGenerator()

    public init() {
        supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        if supportsCoreHaptics { createEngine() }
    }

    /// Spin up the engine ahead of first use (e.g. when the orb appears).
    public func prepare() {
        guard isEnabled else { return }
        if supportsCoreHaptics {
            startEngineIfNeeded()
        } else {
            softImpact.prepare()
            selection.prepare()
        }
    }

    /// Release haptic resources (e.g. when the app backgrounds).
    public func stop() {
        stopResonanceSwell()
        engine?.stop(completionHandler: nil)
        isEngineRunning = false
    }

    // MARK: - Authored events

    /// Resonant glass-like transient followed by a soft decaying bloom.
    public func playOrbPulse(intensity: Float) {
        guard isEnabled else { return }
        let i = clamp(intensity)
        guard supportsCoreHaptics else {
            softImpact.impactOccurred(intensity: CGFloat(0.45 + i * 0.55))
            return
        }
        let events: [CHHapticEvent] = [
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.55 + i * 0.45),
                param(.hapticSharpness, 0.82),
            ], relativeTime: 0),
            // Second, softer "ring" of the glass.
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.25 + i * 0.2),
                param(.hapticSharpness, 0.95),
            ], relativeTime: 0.045),
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                param(.hapticIntensity, 0.35 + i * 0.35),
                param(.hapticSharpness, 0.18),
                param(.attackTime, 0.02),
                param(.decayTime, 0.4),
                param(.releaseTime, 0.25),
            ], relativeTime: 0.02, duration: 0.55),
        ]
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1),
            .init(relativeTime: 0.12, value: 0.7),
            .init(relativeTime: 0.55, value: 0),
        ], relativeTime: 0.02)
        play(events: events, curves: [curve])
    }

    /// Sustained micro-haptic swell while the user holds the orb. Call
    /// repeatedly with rising `progress` (`0...1`); call `stopResonanceSwell()`
    /// on release.
    public func playResonanceSwell(progress: Float) {
        guard isEnabled, supportsCoreHaptics else {
            if isEnabled, progress >= 1 { rigidImpact.impactOccurred(intensity: 0.6) }
            return
        }
        let p = clamp(progress)
        let now = CACurrentMediaTime()

        if swellPlayer == nil {
            startEngineIfNeeded()
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                param(.hapticIntensity, 1),
                param(.hapticSharpness, 0.3),
            ], relativeTime: 0, duration: 30)
            do {
                let pattern = try CHHapticPattern(events: [event], parameters: [])
                let player = try engine?.makeAdvancedPlayer(with: pattern)
                player?.loopEnabled = true
                try player?.start(atTime: CHHapticTimeImmediate)
                swellPlayer = player
            } catch {
                swellPlayer = nil
                return
            }
        }

        // Throttle dynamic parameter traffic to ~60 Hz.
        guard now - lastSwellUpdate > 1.0 / 60.0 else { return }
        lastSwellUpdate = now
        let eased = p * p * (3 - 2 * p)
        let shimmer = 0.04 * sinf(Float(now) * 22) // faint tremolo, like a singing bowl
        let parameters = [
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0.12 + eased * 0.75 + shimmer, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: -0.2 + eased * 0.55, relativeTime: 0),
        ]
        try? swellPlayer?.sendParameters(parameters, atTime: CHHapticTimeImmediate)
    }

    public func stopResonanceSwell() {
        guard let player = swellPlayer else { return }
        swellPlayer = nil
        try? player.stop(atTime: CHHapticTimeImmediate)
    }

    /// Crisp mechanical detent when snapping between presets.
    public func playPresetSnap() {
        guard isEnabled else { return }
        guard supportsCoreHaptics else {
            selection.selectionChanged()
            return
        }
        play(events: [
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.8),
                param(.hapticSharpness, 1.0),
            ], relativeTime: 0),
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.3),
                param(.hapticSharpness, 0.6),
            ], relativeTime: 0.028),
        ])
    }

    /// Subtle spatial tick as a sound node crosses the mixer's concentric
    /// rings. `distance` is the normalized node distance (`0...1`): ticks fire
    /// when a ring boundary is crossed and are softer further out.
    public func playLayerDragTick(distance: Float) {
        guard isEnabled else { return }
        let d = clamp(distance)
        let ringCount: Float = 4
        let ring = (d * ringCount).rounded(.down)
        let previousRing = lastDragDistance < 0 ? ring : (lastDragDistance * ringCount).rounded(.down)
        lastDragDistance = d
        let now = CACurrentMediaTime()
        guard ring != previousRing, now - lastDragTick > 0.035 else { return }
        lastDragTick = now

        guard supportsCoreHaptics else {
            selection.selectionChanged()
            return
        }
        play(events: [
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.55 - d * 0.3),
                param(.hapticSharpness, 0.65 + d * 0.3),
            ], relativeTime: 0),
        ])
    }

    /// Resets ring-crossing memory at the end of a drag gesture.
    public func endLayerDrag() {
        lastDragDistance = -1
    }

    /// Clean double-tap confirmation when a custom soundscape is saved.
    public func playSuccessChime() {
        guard isEnabled else { return }
        guard supportsCoreHaptics else {
            notification.notificationOccurred(.success)
            return
        }
        play(events: [
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.6),
                param(.hapticSharpness, 0.7),
            ], relativeTime: 0),
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                param(.hapticIntensity, 0.95),
                param(.hapticSharpness, 0.9),
            ], relativeTime: 0.11),
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                param(.hapticIntensity, 0.25),
                param(.hapticSharpness, 0.2),
                param(.decayTime, 0.3),
            ], relativeTime: 0.12, duration: 0.3),
        ])
    }

    // MARK: - Engine management

    private func createEngine() {
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            // Handlers run on an internal CoreHaptics queue: keep them
            // nonisolated (@Sendable) and hop to the main actor explicitly.
            engine.resetHandler = { @Sendable [weak self] in
                Task { @MainActor in self?.handleEngineReset() }
            }
            engine.stoppedHandler = { @Sendable [weak self] _ in
                Task { @MainActor in self?.handleEngineStopped() }
            }
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    private func startEngineIfNeeded() {
        guard let engine, !isEngineRunning else { return }
        do {
            try engine.start()
            isEngineRunning = true
        } catch {
            isEngineRunning = false
        }
    }

    private func handleEngineReset() {
        // The server restarted: players are invalid, restart the engine.
        isEngineRunning = false
        swellPlayer = nil
        startEngineIfNeeded()
    }

    private func handleEngineStopped() {
        isEngineRunning = false
        swellPlayer = nil
    }

    private func play(events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) {
        startEngineIfNeeded()
        guard let engine else { return }
        do {
            let pattern = try CHHapticPattern(events: events, parameterCurves: curves)
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // One retry after a cold start (auto-shutdown may have stopped it).
            isEngineRunning = false
            startEngineIfNeeded()
            if let pattern = try? CHHapticPattern(events: events, parameterCurves: curves),
               let player = try? engine.makePlayer(with: pattern) {
                try? player.start(atTime: CHHapticTimeImmediate)
            }
        }
    }

    private func param(_ id: CHHapticEvent.ParameterID, _ value: Float) -> CHHapticEventParameter {
        CHHapticEventParameter(parameterID: id, value: clamp(value))
    }

    private func clamp(_ value: Float) -> Float { min(max(value, 0), 1) }
}
