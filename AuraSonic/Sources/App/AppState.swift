//
//  AppState.swift
//  AuraSonic
//
//  Central main-actor coordinator. Owns the audio engine, motion and haptics,
//  and turns user intent (preset swipes, orb taps/holds, mixer drags, timers)
//  into coordinated audio + visual + haptic responses.
//
//  Persistence is intentionally kept out of this type: Phase 2 views insert
//  `makeSavedSoundscape(named:)` results into their `ModelContext` and
//  persist `ListeningSessionSummary` values delivered via `onSessionCompleted`.
//

import Foundation
import Observation
import QuartzCore
import SwiftUI
import simd

// MARK: - Tabs

public enum AppTab: String, CaseIterable, Identifiable, Sendable {
    /// Full-screen orb experience.
    case sanctuary
    /// 3D perspective spatial mixer.
    case mixer
    /// Preset catalog + saved mixes.
    case library
    /// Listening insights.
    case atlas

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sanctuary: "Sanctuary"
        case .mixer: "Spatial Mixer"
        case .library: "Library"
        case .atlas: "Atlas"
        }
    }

    public var symbolName: String {
        switch self {
        case .sanctuary: "circle.hexagongrid.fill"
        case .mixer: "dot.radiowaves.left.and.right"
        case .library: "square.stack.3d.up.fill"
        case .atlas: "chart.xyaxis.line"
        }
    }
}

// MARK: - AppState

@Observable
@MainActor
public final class AppState {

    // MARK: Dependencies

    public let audioEngine: SpatialAudioEngine
    public let motionManager: MotionManager
    public let haptics: HapticsEngine

    // MARK: Observable UI state

    public private(set) var selectedPreset: SoundscapePreset
    public var selectedTab: AppTab = .sanctuary
    public private(set) var telemetry: RenderTelemetry = .idle

    /// Chosen sleep/focus timer length in minutes (`0` = off).
    public private(set) var breathingTimerMinutes: Int = 0
    /// Seconds left on the running timer, `nil` when no timer runs.
    public private(set) var remainingTimerSeconds: Int?

    public var isInspectorPresented = false
    public var isMixSaveSheetPresented = false

    /// Last touch on the orb, normalized `-1...1` (y up).
    public private(set) var orbTouchPoint: SIMD2<Float> = .zero
    /// Decaying tap envelope driving the shader's `touchRipple` (`0...1`).
    public private(set) var orbPulseIntensity: Float = 0
    /// Hold-to-resonate amount (`0...1`).
    public private(set) var orbResonanceBoost: Float = 0
    public private(set) var isOrbHeld = false

    /// `true` after mixer edits that have not been saved as a custom mix.
    public private(set) var hasUnsavedChanges = false
    public private(set) var sessionStartedAt: Date?

    /// Delivered when a listening session ends (≥ `minimumSessionSeconds`).
    @ObservationIgnored public var onSessionCompleted: (@MainActor (ListeningSessionSummary) -> Void)?

    public static let timerOptions: [Int] = [0, 5, 10, 15, 20, 30, 45, 60, 90]
    public static let minimumSessionSeconds: Double = 30

    // MARK: Private

    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var orbAnimationTask: Task<Void, Never>?
    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    @ObservationIgnored private var sessionEnergySum: Double = 0
    @ObservationIgnored private var sessionEnergySamples = 0
    @ObservationIgnored private var sessionPeakDecibels: Float = -120
    @ObservationIgnored private var sessionPresetID: String = ""
    @ObservationIgnored private var sessionPresetTitle: String = ""
    @ObservationIgnored private var lastSentResonance: Float = 0
    @ObservationIgnored private var hasBootstrapped = false

    // MARK: Init

    public init(
        preset: SoundscapePreset = SoundscapePreset.catalog[0],
        audioEngine: SpatialAudioEngine? = nil,
        motionManager: MotionManager? = nil,
        haptics: HapticsEngine? = nil
    ) {
        self.selectedPreset = preset
        self.audioEngine = audioEngine ?? SpatialAudioEngine(preset: preset)
        self.motionManager = motionManager ?? MotionManager()
        self.haptics = haptics ?? HapticsEngine()
    }

    /// Call once when the root view appears.
    public func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        motionManager.start()
        haptics.prepare()
        if audioEngine.currentPreset.id != selectedPreset.id {
            audioEngine.applyPreset(selectedPreset)
        }
    }

    // MARK: - Lifecycle

    public func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            motionManager.start()
            haptics.prepare()
        case .background:
            // Audio keeps playing (requires the `audio` UIBackgroundMode);
            // sensors and haptics are released to save power.
            motionManager.stop()
            haptics.stop()
            endOrbHold()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Playback

    public var isPlaying: Bool { audioEngine.isPlaying }

    public func togglePlayback() {
        isPlaying ? stopPlayback() : startPlayback()
    }

    public func startPlayback() {
        guard !audioEngine.isPlaying else { return }
        audioEngine.start()
        beginSession()
    }

    public func stopPlayback() {
        guard audioEngine.isPlaying else { return }
        audioEngine.stop()
        endSession()
        cancelTimer()
    }

    // MARK: - Presets

    /// Switches soundscape with an audio crossfade, palette glide (renderer)
    /// and a haptic detent. Starts a fresh listening session if playing.
    public func selectPreset(_ preset: SoundscapePreset) {
        guard preset != selectedPreset else { return }
        let wasPlaying = audioEngine.isPlaying
        if wasPlaying { endSession() }

        selectedPreset = preset
        hasUnsavedChanges = false
        audioEngine.applyPreset(preset)
        haptics.playPresetSnap()
        // A small visual "breath" on the orb to mark the change.
        orbTouchPoint = .zero
        orbPulseIntensity = max(orbPulseIntensity, 0.55)
        startOrbAnimationIfNeeded()

        if wasPlaying { beginSession() }
    }

    /// Cycles through the built-in catalog (e.g. horizontal swipes).
    public func selectAdjacentPreset(offset: Int) {
        let catalog = SoundscapePreset.catalog
        guard !catalog.isEmpty else { return }
        let current = catalog.firstIndex { $0.id == selectedPreset.id } ?? 0
        let next = ((current + offset) % catalog.count + catalog.count) % catalog.count
        selectPreset(catalog[next])
    }

    // MARK: - Mixer editing

    public func updateLayer(_ layer: SoundLayerConfig) {
        selectedPreset = selectedPreset.replacingLayer(layer)
        audioEngine.updateLayer(layer)
        hasUnsavedChanges = true
    }

    /// Live drag of a sound node across the spatial stage.
    public func moveLayer(_ layerID: SoundLayerConfig.ID, to position: SpatialCoordinate) {
        guard var layer = selectedPreset.layers.first(where: { $0.id == layerID }) else { return }
        layer.position = position
        selectedPreset = selectedPreset.replacingLayer(layer)
        audioEngine.updateLayerPosition(layerID, position: position)
        haptics.playLayerDragTick(distance: position.distance)
        hasUnsavedChanges = true
    }

    public func endLayerDrag() {
        haptics.endLayerDrag()
    }

    public func toggleMute(_ layerID: SoundLayerConfig.ID) {
        guard var layer = selectedPreset.layers.first(where: { $0.id == layerID }) else { return }
        layer.isMuted.toggle()
        updateLayer(layer)
        haptics.playPresetSnap()
    }

    public func updateReverb(_ wetMix: Float) {
        selectedPreset.reverbWetMix = min(max(wetMix, 0), 1)
        audioEngine.updateReverb(wetMix)
        hasUnsavedChanges = true
    }

    /// Restores the unedited built-in version of the current preset.
    public func resetCurrentPreset() {
        guard let original = SoundscapePreset.preset(withID: selectedPreset.id) else { return }
        selectedPreset = original
        audioEngine.applyPreset(original)
        hasUnsavedChanges = false
    }

    // MARK: - Saving mixes

    /// Builds a SwiftData row for the current mix. The caller inserts it into
    /// its `ModelContext`, then calls `confirmMixSaved(_:)`.
    public func makeSavedSoundscape(named name: String) -> SavedSoundscape {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "\(selectedPreset.title) Mix" : trimmed
        return SavedSoundscape(name: title, preset: selectedPreset)
    }

    /// Adopts the saved mix as the active preset and celebrates.
    public func confirmMixSaved(_ saved: SavedSoundscape) {
        selectedPreset = saved.makePreset()
        hasUnsavedChanges = false
        isMixSaveSheetPresented = false
        haptics.playSuccessChime()
    }

    // MARK: - Sleep / focus timer

    /// Starts (or restarts) a countdown; when it reaches zero playback fades
    /// out and stops. `0` minutes cancels.
    public func startTimer(minutes: Int) {
        cancelTimer()
        breathingTimerMinutes = max(0, minutes)
        guard minutes > 0 else { return }
        remainingTimerSeconds = minutes * 60
        if !audioEngine.isPlaying { startPlayback() }

        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                guard let remaining = self.remainingTimerSeconds else { return }
                if remaining <= 1 {
                    self.remainingTimerSeconds = nil
                    self.breathingTimerMinutes = 0
                    self.timerTask = nil
                    self.timerDidFinish()
                    return
                }
                self.remainingTimerSeconds = remaining - 1
            }
        }
    }

    public func cancelTimer() {
        timerTask?.cancel()
        timerTask = nil
        remainingTimerSeconds = nil
        breathingTimerMinutes = 0
    }

    /// `mm:ss` for the running timer, `nil` when idle.
    public var remainingTimerText: String? {
        guard let seconds = remainingTimerSeconds else { return nil }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Timer progress `0...1` (1 = just started).
    public var timerProgress: Double {
        guard let seconds = remainingTimerSeconds, breathingTimerMinutes > 0 else { return 0 }
        return Double(seconds) / Double(breathingTimerMinutes * 60)
    }

    private func timerDidFinish() {
        haptics.playSuccessChime()
        stopPlayback()
    }

    // MARK: - Orb interaction

    /// Tap on the orb: ripple from the touch point, audible resonance pulse
    /// and a glass-like haptic.
    public func handleOrbTap(at point: SIMD2<Float>, intensity: Float = 0.8) {
        let clampedPoint = simd_clamp(point, SIMD2(repeating: -1), SIMD2(repeating: 1))
        let amount = min(max(intensity, 0), 1)
        orbTouchPoint = clampedPoint
        orbPulseIntensity = 1
        audioEngine.triggerResonancePulse(intensity: amount)
        haptics.playOrbPulse(intensity: amount)
        startOrbAnimationIfNeeded()
    }

    /// Long-press began: resonance swells while held.
    public func beginOrbHold(at point: SIMD2<Float>) {
        orbTouchPoint = simd_clamp(point, SIMD2(repeating: -1), SIMD2(repeating: 1))
        isOrbHeld = true
        orbPulseIntensity = max(orbPulseIntensity, 0.6)
        startOrbAnimationIfNeeded()
    }

    /// Finger moved while touching the orb: ripple origin follows and the key
    /// light is steered like a manual tilt.
    public func updateOrbTouch(at point: SIMD2<Float>) {
        let clampedPoint = simd_clamp(point, SIMD2(repeating: -1), SIMD2(repeating: 1))
        orbTouchPoint = clampedPoint
        motionManager.setManualTilt(pitch: clampedPoint.y, roll: clampedPoint.x)
    }

    /// Long-press / drag ended: release bloom, haptic swell stops, tilt eases back.
    public func endOrbHold() {
        guard isOrbHeld else {
            motionManager.releaseManualTilt()
            return
        }
        isOrbHeld = false
        haptics.stopResonanceSwell()
        motionManager.releaseManualTilt()
        if orbResonanceBoost > 0.5 {
            audioEngine.triggerResonancePulse(intensity: orbResonanceBoost)
            haptics.playOrbPulse(intensity: orbResonanceBoost)
            orbPulseIntensity = 1
        }
        startOrbAnimationIfNeeded()
    }

    /// Per-frame snapshot for the Metal renderer (read outside SwiftUI body,
    /// so it never triggers view invalidation).
    public func makeOrbFrameInput() -> OrbFrameInput {
        let metrics = audioEngine.metrics
        return OrbFrameInput(
            bass: metrics.bassEnergy,
            mid: metrics.midEnergy,
            treble: metrics.trebleEnergy,
            rms: min(metrics.rmsLevel * 3, 1),
            tilt: motionManager.vector.tilt,
            touchPoint: orbTouchPoint,
            touchRipple: orbPulseIntensity,
            resonanceBoost: orbResonanceBoost,
            palette: selectedPreset.palette
        )
    }

    public func updateTelemetry(_ telemetry: RenderTelemetry) {
        self.telemetry = telemetry
    }

    /// 60 Hz envelope loop for tap pulses and hold resonance; exits when idle.
    private func startOrbAnimationIfNeeded() {
        guard orbAnimationTask == nil else { return }
        orbAnimationTask = Task { [weak self] in
            var last = CACurrentMediaTime()
            while !Task.isCancelled {
                try? await Task.sleep(for: .nanoseconds(16_666_667))
                guard let self else { return }
                let now = CACurrentMediaTime()
                let dt = Float(min(now - last, 0.1))
                last = now
                if !self.stepOrbEnvelopes(dt: dt) {
                    self.orbAnimationTask = nil
                    return
                }
            }
        }
    }

    /// Returns `false` once everything has settled.
    private func stepOrbEnvelopes(dt: Float) -> Bool {
        // Tap ripple: exponential decay (~0.35 s time constant).
        if orbPulseIntensity > 0 {
            orbPulseIntensity *= expf(-dt * 2.9)
            if orbPulseIntensity < 0.002 { orbPulseIntensity = 0 }
        }

        // Hold resonance: ease toward 1 while held, relax on release.
        if isOrbHeld {
            orbResonanceBoost += (1 - orbResonanceBoost) * (1 - expf(-dt / 0.9))
            haptics.playResonanceSwell(progress: orbResonanceBoost)
        } else if orbResonanceBoost > 0 {
            orbResonanceBoost *= expf(-dt * 2.2)
            if orbResonanceBoost < 0.002 { orbResonanceBoost = 0 }
        }

        // Only touch the audio parameter bridge on meaningful changes.
        if abs(orbResonanceBoost - lastSentResonance) > 0.01 || (orbResonanceBoost == 0 && lastSentResonance != 0) {
            lastSentResonance = orbResonanceBoost
            audioEngine.setResonanceHold(orbResonanceBoost)
        }

        return isOrbHeld || orbPulseIntensity > 0 || orbResonanceBoost > 0
    }

    // MARK: - Session tracking

    private func beginSession() {
        sessionTask?.cancel()
        sessionStartedAt = .now
        sessionPresetID = selectedPreset.id
        sessionPresetTitle = selectedPreset.title
        sessionEnergySum = 0
        sessionEnergySamples = 0
        sessionPeakDecibels = -120

        sessionTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                let metrics = self.audioEngine.metrics
                self.sessionEnergySum += Double(metrics.overallEnergy)
                self.sessionEnergySamples += 1
                self.sessionPeakDecibels = max(self.sessionPeakDecibels, metrics.decibels)
            }
        }
    }

    private func endSession() {
        sessionTask?.cancel()
        sessionTask = nil
        guard let start = sessionStartedAt else { return }
        sessionStartedAt = nil
        let duration = Date.now.timeIntervalSince(start)
        guard duration >= Self.minimumSessionSeconds else { return }
        let average = sessionEnergySamples > 0 ? Float(sessionEnergySum / Double(sessionEnergySamples)) : 0
        let summary = ListeningSessionSummary(
            presetId: sessionPresetID,
            presetTitle: sessionPresetTitle,
            startedAt: start,
            durationSeconds: duration,
            averageEnergy: average,
            peakDecibels: sessionPeakDecibels
        )
        onSessionCompleted?(summary)
    }

    /// Duration of the in-progress session in seconds (0 when idle).
    public var currentSessionDuration: TimeInterval {
        sessionStartedAt.map { Date.now.timeIntervalSince($0) } ?? 0
    }
}
