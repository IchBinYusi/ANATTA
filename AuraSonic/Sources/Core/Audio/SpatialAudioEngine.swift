//
//  SpatialAudioEngine.swift
//  AuraSonic
//
//  AVAudioEngine graph:
//
//    [SynthKernel × 5] → AVAudioSourceNode × 5 ──► AVAudioEnvironmentNode (HRTF-HQ,
//                                                   distance attenuation, hall reverb)
//                                                        │
//                                                        ▼
//                                     mainMixerNode ──► outputNode
//                                          │
//                                          └─ tap (1024) → AnalysisRingBuffer
//
//  A main-actor pump (~60 Hz) reads the ring with a real-time playhead and
//  runs `SpectrumAnalyzer`, so visuals update smoothly even though iOS taps
//  deliver audio in ~100 ms chunks. If the audio session/engine cannot start
//  (restricted previews, simulators without output), the same synth kernels
//  are rendered offline by the pump — a deterministic synthetic driver that
//  keeps the orb and meters alive with *the actual soundscape's* spectrum.
//

import AVFoundation
import Foundation
import Observation
import QuartzCore
import os

// MARK: - Engine

@Observable
@MainActor
public final class SpatialAudioEngine {

    public enum PlaybackMode: String, Sendable {
        /// Engine idle.
        case stopped
        /// Real AVAudioEngine output with HRTF spatialization.
        case spatialAudio
        /// Audio hardware unavailable; kernels rendered offline for visuals only.
        case syntheticPreview
    }

    // MARK: Observable state

    public private(set) var metrics: AudioMetrics = .silent
    public private(set) var isPlaying = false
    public private(set) var mode: PlaybackMode = .stopped
    public private(set) var currentPreset: SoundscapePreset
    public private(set) var layers: [SoundLayerConfig]
    public private(set) var reverbWetMix: Float
    public private(set) var isHeadphoneRoute = false
    public private(set) var routeName = "Speaker"
    public private(set) var lastErrorDescription: String?
    /// Output volume, `0...1`. Change with `setMasterVolume(_:)`.
    public private(set) var masterVolume: Float = 0.9

    public var isUsingSyntheticFallback: Bool { mode == .syntheticPreview }

    // MARK: Graph

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let environment = AVAudioEnvironmentNode()
    @ObservationIgnored private let kernels: [SynthLayerKind: SynthKernel]
    @ObservationIgnored private var sourceNodes: [SynthLayerKind: AVAudioSourceNode] = [:]
    @ObservationIgnored private let analyzer = SpectrumAnalyzer()
    @ObservationIgnored private let ring = AnalysisRingBuffer(capacity: 1 << 15)
    @ObservationIgnored private let renderSampleRate: Double = 48_000
    @ObservationIgnored private var isGraphBuilt = false
    @ObservationIgnored private var isTapInstalled = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    // MARK: Pump / bookkeeping

    @ObservationIgnored private var pumpTask: Task<Void, Never>?
    @ObservationIgnored private var lastPumpTime: CFTimeInterval = 0
    @ObservationIgnored private var playhead: Double = 0
    @ObservationIgnored private var analysisWindow: [Float]
    @ObservationIgnored private var fallbackMix: [Float]
    @ObservationIgnored private var strikeCounter: UInt32 = 0
    @ObservationIgnored private var stopGeneration = 0
    @ObservationIgnored private var resumeAfterInterruption = false

    private static let pumpInterval: Duration = .nanoseconds(16_666_667)
    private static let startFadeSeconds: Float = 1.6
    private static let stopFadeSeconds: Float = 0.45
    private static let crossfadeSeconds: Float = 1.4
    private static let editRampSeconds: Float = 0.08

    // MARK: Init

    public init(preset: SoundscapePreset = SoundscapePreset.catalog[0]) {
        currentPreset = preset
        layers = preset.layers
        reverbWetMix = preset.reverbWetMix
        analysisWindow = [Float](repeating: 0, count: SpectrumAnalyzer.Configuration.standard.fftSize)
        fallbackMix = [Float](repeating: 0, count: 8192)

        var kernels: [SynthLayerKind: SynthKernel] = [:]
        for kind in SynthLayerKind.allCases {
            var params = LayerParameters()
            if let layer = preset.layer(for: kind) {
                params.apply(layer: layer, preset: preset)
            } else {
                params.isMuted = true
            }
            kernels[kind] = SynthKernel(kind: kind, sampleRate: renderSampleRate, initial: params)
        }
        self.kernels = kernels
    }

    // MARK: - Transport

    public func start() {
        guard !isPlaying else { return }
        stopGeneration &+= 1

        // Always (re)try real hardware first; fall back to the synthetic
        // driver only if the session or engine refuses to start.
        do {
            try configureSession()
            buildGraphIfNeeded()
            installTapIfNeeded()
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
            mode = .spatialAudio
            lastErrorDescription = nil
        } catch {
            lastErrorDescription = error.localizedDescription
            mode = .syntheticPreview
        }

        isPlaying = true
        setMasterLevel(1, rampSeconds: Self.startFadeSeconds)
        startPumpIfNeeded()
    }

    public func stop() {
        guard isPlaying else { return }
        isPlaying = false
        resumeAfterInterruption = false
        setMasterLevel(0, rampSeconds: Self.stopFadeSeconds)

        stopGeneration &+= 1
        let generation = stopGeneration
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(Self.stopFadeSeconds * 1000 * 2.2)))
            guard let self, self.stopGeneration == generation, !self.isPlaying else { return }
            if self.engine.isRunning { self.engine.pause() }
            self.mode = .stopped
        }
    }

    public func togglePlayback() {
        isPlaying ? stop() : start()
    }

    // MARK: - Soundscape control

    /// Switches soundscape with a smooth gain crossfade and frequency glide.
    public func applyPreset(_ preset: SoundscapePreset) {
        currentPreset = preset
        layers = preset.layers
        reverbWetMix = preset.reverbWetMix
        for kind in SynthLayerKind.allCases {
            let layer = preset.layer(for: kind)
            pushLayer(kind: kind, layer: layer, preset: preset, rampSeconds: Self.crossfadeSeconds)
        }
        applySpatialState()
    }

    /// Applies an edited layer (gain / tone / texture / mute / position).
    public func updateLayer(_ layer: SoundLayerConfig) {
        if let index = layers.firstIndex(where: { $0.id == layer.id || $0.kind == layer.kind }) {
            layers[index] = layer
        } else {
            layers.append(layer)
        }
        currentPreset = currentPreset.replacingLayer(layer)
        pushLayer(kind: layer.kind, layer: layer, preset: currentPreset, rampSeconds: Self.editRampSeconds)
        applyPosition(layer)
    }

    /// Moves a layer around the listener (HRTF position + stereo pan).
    public func updateLayerPosition(_ layerID: SoundLayerConfig.ID, position: SpatialCoordinate) {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return }
        var layer = layers[index]
        layer.position = position
        layers[index] = layer
        currentPreset = currentPreset.replacingLayer(layer)
        let pan = position.stereoPan
        kernels[layer.kind]?.state.update { $0.pan = pan }
        applyPosition(layer)
    }

    /// Environment reverb blend, `0...1`.
    public func updateReverb(_ wetMix: Float) {
        reverbWetMix = min(max(wetMix, 0), 1)
        currentPreset.reverbWetMix = reverbWetMix
        applyReverb()
    }

    /// Briefly swells harmonic shimmer, opens filters and fires a chime
    /// cascade — the audible answer to tapping the orb.
    public func triggerResonancePulse(intensity: Float) {
        strikeCounter &+= 1
        let token = strikeCounter
        let amount = min(max(intensity, 0), 1)
        for kernel in kernels.values {
            kernel.state.update {
                $0.strikeToken = token
                $0.strikeIntensity = amount
            }
        }
    }

    /// Sustained resonance while the user holds the orb, `0...1`.
    public func setResonanceHold(_ amount: Float) {
        let value = min(max(amount, 0), 1)
        for kernel in kernels.values {
            kernel.state.update { $0.resonanceHold = value }
        }
    }

    /// Rotates the virtual listener (e.g. from device yaw) in degrees.
    public func setListenerOrientation(yawDegrees: Float, pitchDegrees: Float = 0) {
        environment.listenerAngularOrientation = AVAudio3DAngularOrientation(yaw: yawDegrees, pitch: pitchDegrees, roll: 0)
    }

    public func setMasterVolume(_ volume: Float) {
        masterVolume = min(max(volume, 0), 1)
        engine.mainMixerNode.outputVolume = masterVolume
    }

    /// Latest post-gain RMS of a single layer.
    public func level(for kind: SynthLayerKind) -> Float {
        kernels[kind]?.state.level ?? 0
    }

    // MARK: - Parameter plumbing

    private func pushLayer(kind: SynthLayerKind, layer: SoundLayerConfig?, preset: SoundscapePreset, rampSeconds: Float) {
        guard let kernel = kernels[kind] else { return }
        let gain = layer?.gain ?? 0
        let tone = layer?.tone ?? 0.5
        let texture = layer?.texture ?? 0.5
        let muted = layer?.isMuted ?? true
        let pan = layer?.position.stereoPan ?? 0
        let base = preset.baseFrequency
        let pulse = preset.pulseHz
        kernel.state.update {
            $0.gain = gain
            $0.tone = tone
            $0.texture = texture
            $0.isMuted = muted
            $0.pan = pan
            $0.baseFrequency = base
            $0.pulseRate = pulse
            $0.gainRampSeconds = rampSeconds
        }
    }

    private func setMasterLevel(_ level: Float, rampSeconds: Float) {
        for kernel in kernels.values {
            kernel.state.update {
                $0.masterLevel = level
                $0.gainRampSeconds = rampSeconds
            }
        }
    }

    private func applySpatialState() {
        for layer in layers { applyPosition(layer) }
        applyReverb()
    }

    private func applyPosition(_ layer: SoundLayerConfig) {
        guard let node = sourceNodes[layer.kind], !layer.kind.isStereo else { return }
        node.position = layer.position.audioPoint
    }

    private func applyReverb() {
        for (kind, node) in sourceNodes where !kind.isStereo {
            node.reverbBlend = reverbWetMix
        }
        environment.reverbParameters.level = -10 + reverbWetMix * 10
    }

    private func applyRenderingAlgorithm() {
        let algorithm: AVAudio3DMixingRenderingAlgorithm = isHeadphoneRoute ? .HRTFHQ : .auto
        for (kind, node) in sourceNodes where !kind.isStereo {
            node.renderingAlgorithm = algorithm
        }
    }

    // MARK: - Graph construction

    private func buildGraphIfNeeded() {
        guard !isGraphBuilt else { return }
        isGraphBuilt = true

        engine.attach(environment)
        let hardwareRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let outputRate = hardwareRate > 0 ? hardwareRate : renderSampleRate
        let environmentFormat = AVAudioFormat(standardFormatWithSampleRate: outputRate, channels: 2)
        engine.connect(environment, to: engine.mainMixerNode, format: environmentFormat)

        environment.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        environment.listenerAngularOrientation = AVAudio3DAngularOrientation(yaw: 0, pitch: 0, roll: 0)
        environment.outputType = .auto

        let attenuation = environment.distanceAttenuationParameters
        attenuation.distanceAttenuationModel = .inverse
        attenuation.referenceDistance = 0.8
        attenuation.maximumDistance = SpatialCoordinate.stageRadiusMeters * 2.5
        attenuation.rolloffFactor = 0.65

        let reverb = environment.reverbParameters
        reverb.enable = true
        reverb.loadFactoryReverbPreset(.largeHall2)
        reverb.filterParameters.bypass = false
        reverb.filterParameters.filterType = .lowPass
        reverb.filterParameters.frequency = 7_500

        for kind in SynthLayerKind.allCases {
            guard let kernel = kernels[kind] else { continue }
            let (node, format) = AudioGraphFactory.makeSourceNode(for: kernel)
            engine.attach(node)
            engine.connect(node, to: environment, format: format)
            if kind.isStereo {
                // Binaural beats need clean, unmixed L/R channels.
                node.sourceMode = .bypass
            } else {
                node.sourceMode = .pointSource
                node.obstruction = 0
                node.occlusion = 0
            }
            sourceNodes[kind] = node
        }

        engine.mainMixerNode.outputVolume = masterVolume
        applyRenderingAlgorithm()
        applySpatialState()
    }

    private func installTapIfNeeded() {
        guard !isTapInstalled else { return }
        isTapInstalled = true
        let mixer = engine.mainMixerNode
        mixer.installTap(onBus: 0, bufferSize: 1024, format: nil, block: AudioGraphFactory.makeTapBlock(ring: ring))
    }

    // MARK: - Audio session

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setSupportsMultichannelContent(true)
        try? session.setPreferredIOBufferDuration(0.010)
        try session.setActive(true)
        installObserversIfNeeded()
        refreshRoute()
    }

    private func refreshRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let headphoneTypes: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
        isHeadphoneRoute = outputs.contains { headphoneTypes.contains($0.portType) }
        routeName = outputs.first?.portName ?? "Speaker"
        applyRenderingAlgorithm()
    }

    private func installObserversIfNeeded() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated { self?.handleInterruption(typeRaw: type, optionsRaw: options) }
        })

        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated { self?.handleRouteChange(reasonRaw: reason) }
        })

        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMediaServicesReset() }
        })

        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleConfigurationChange() }
        })
    }

    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            resumeAfterInterruption = isPlaying
            if isPlaying {
                isPlaying = false
                setMasterLevel(0, rampSeconds: 0.01)
            }
            mode = .stopped
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw ?? 0)
            if options.contains(.shouldResume) && resumeAfterInterruption {
                start()
            }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    private func handleRouteChange(reasonRaw: UInt?) {
        refreshRoute()
        guard let reasonRaw, let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        // Headphones unplugged: pause rather than blast the speaker.
        if reason == .oldDeviceUnavailable && isPlaying {
            stop()
        }
    }

    private func handleConfigurationChange() {
        // The engine stops itself when the hardware format changes; restart it.
        guard isPlaying, mode == .spatialAudio, !engine.isRunning else { return }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            lastErrorDescription = error.localizedDescription
            mode = .syntheticPreview
        }
    }

    private func handleMediaServicesReset() {
        // All AVAudio objects are invalid after a media-services reset: rebuild.
        let wasPlaying = isPlaying
        isPlaying = false
        engine.stop()
        if isTapInstalled {
            engine.mainMixerNode.removeTap(onBus: 0)
            isTapInstalled = false
        }
        for node in sourceNodes.values { engine.detach(node) }
        sourceNodes.removeAll()
        engine.detach(environment)
        isGraphBuilt = false
        mode = .stopped
        if wasPlaying { start() }
    }

    // MARK: - Metrics pump

    private func startPumpIfNeeded() {
        guard pumpTask == nil else { return }
        lastPumpTime = CACurrentMediaTime()
        playhead = Double(ring.totalWritten)
        pumpTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.pumpTick(now: CACurrentMediaTime()) {
                    self.pumpTask = nil
                    return
                }
                try? await Task.sleep(for: Self.pumpInterval)
            }
        }
    }

    /// One ~60 Hz analysis frame. Returns `false` when the pump may sleep.
    private func pumpTick(now: CFTimeInterval) -> Bool {
        let dt = min(max(now - lastPumpTime, 0), 0.1)
        lastPumpTime = now

        var next: AudioMetrics
        switch mode {
        case .spatialAudio:
            next = analyzeRing(advancing: dt)
        case .syntheticPreview:
            renderSyntheticFrames(Int(dt * renderSampleRate))
            next = analyzeRing(advancing: dt)
        case .stopped:
            // Feed silence so the smoothed spectrum glides down naturally.
            for i in analysisWindow.indices { analysisWindow[i] = 0 }
            next = analysisWindow.withUnsafeBufferPointer { analyzer.analyze($0, sampleRate: renderSampleRate) }
        }

        var levels: [SynthLayerKind: Float] = [:]
        for (kind, kernel) in kernels { levels[kind] = kernel.state.level }
        next.layerLevels = levels
        metrics = next

        if mode == .stopped {
            let settled = next.rmsLevel < 1e-4 && (next.spectrum.max() ?? 0) < 0.002
            if settled {
                metrics = AudioMetrics(layerLevels: levels.mapValues { _ in 0 }, sampleRate: next.sampleRate)
                return false
            }
        }
        return true
    }

    /// Reads a 1024-sample window trailing the tap's write head by a steady
    /// real-time playhead (smooth 60 Hz frames from ~10 Hz tap deliveries).
    private func analyzeRing(advancing dt: Double) -> AudioMetrics {
        let (total, sampleRate) = ring.status
        let window = analysisWindow.count
        let targetLatency = 0.05 * sampleRate
        let maxLag = 0.35 * sampleRate

        playhead += dt * sampleRate
        let totalD = Double(total)
        if playhead > totalD { playhead = totalD }
        if totalD - playhead > maxLag { playhead = totalD - targetLatency }

        let end = Int(playhead)
        analysisWindow.withUnsafeMutableBufferPointer { buffer in
            ring.copyWindow(endingAt: end, count: window, into: buffer.baseAddress!)
        }
        return analysisWindow.withUnsafeBufferPointer { analyzer.analyze($0, sampleRate: sampleRate) }
    }

    /// Deterministic synthetic driver: renders the real synth kernels offline
    /// (no audio hardware), mixes them to mono and feeds the analysis ring.
    private func renderSyntheticFrames(_ frameCount: Int) {
        let frames = min(max(frameCount, 0), fallbackMix.count)
        guard frames > 0 else { return }
        fallbackMix.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            base.update(repeating: 0, count: frames)
            for kind in SynthLayerKind.allCases {
                kernels[kind]?.accumulateMono(into: base, frames: frames)
            }
            let gain = masterVolume * 0.8
            for i in 0..<frames { base[i] *= gain }
            ring.write(base, count: frames, sampleRate: renderSampleRate)
        }
    }
}

// MARK: - Nonisolated graph factory

/// Builds the real-time closures *outside* the main actor. The render and
/// tap block types are not `Sendable` in the SDK, so a closure formed inside a
/// `@MainActor` method would be inferred main-actor-isolated and trap with a
/// dynamic isolation check when Core Audio calls it on its render thread.
enum AudioGraphFactory {
    nonisolated static func makeSourceNode(for kernel: SynthKernel) -> (AVAudioSourceNode, AVAudioFormat) {
        let format = AVAudioFormat(standardFormatWithSampleRate: kernel.sampleRate, channels: kernel.isStereo ? 2 : 1)
            ?? AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let node = AVAudioSourceNode(format: format) { isSilence, _, frameCount, bufferList in
            kernel.render(isSilence: isSilence, frameCount: frameCount, bufferList: bufferList)
        }
        return (node, format)
    }

    nonisolated static func makeTapBlock(ring: AnalysisRingBuffer) -> AVAudioNodeTapBlock {
        { buffer, _ in ring.ingest(buffer) }
    }
}

// MARK: - Analysis ring buffer

/// Mono ring buffer of the most recent output audio. Written by the tap thread
/// (or the synthetic driver), read by the main-actor pump. Guarded by an
/// `OSAllocatedUnfairLock`; critical sections are short memcpy-style loops and
/// this buffer is never touched from the real-time render thread.
public final class AnalysisRingBuffer: @unchecked Sendable {
    public let capacity: Int
    private let mask: Int
    private let storage: UnsafeMutablePointer<Float>
    private let lock = OSAllocatedUnfairLock()
    private var written = 0
    private var sampleRate: Double = 48_000

    public init(capacity: Int) {
        precondition(capacity > 0 && capacity & (capacity - 1) == 0, "capacity must be a power of two")
        self.capacity = capacity
        self.mask = capacity - 1
        storage = .allocate(capacity: capacity)
        storage.initialize(repeating: 0, count: capacity)
    }

    deinit {
        storage.deinitialize(count: capacity)
        storage.deallocate()
    }

    /// Total samples ever written and the current sample rate.
    public var status: (total: Int, sampleRate: Double) {
        lock.lock()
        defer { lock.unlock() }
        return (written, sampleRate)
    }

    public var totalWritten: Int { status.total }

    /// Downmixes an engine tap buffer (any channel layout) into the ring.
    public func ingest(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        let channelCount = max(Int(buffer.format.channelCount), 1)
        let interleaved = buffer.format.isInterleaved
        let scale = 1 / Float(channelCount)
        let rate = buffer.format.sampleRate

        lock.lock()
        defer { lock.unlock() }
        if rate > 0 { sampleRate = rate }
        for i in 0..<frames {
            var sum: Float = 0
            if interleaved {
                let frame = channels[0] + i * channelCount
                for c in 0..<channelCount { sum += frame[c] }
            } else {
                for c in 0..<channelCount { sum += channels[c][i] }
            }
            storage[(written + i) & mask] = sum * scale
        }
        written += frames
    }

    /// Appends mono samples (synthetic driver).
    public func write(_ source: UnsafePointer<Float>, count: Int, sampleRate rate: Double) {
        lock.lock()
        defer { lock.unlock() }
        sampleRate = rate
        for i in 0..<count {
            storage[(written + i) & mask] = source[i]
        }
        written += count
    }

    /// Copies `count` samples ending at absolute index `end` (exclusive).
    /// Positions that are not (or no longer) in the ring read as silence.
    public func copyWindow(endingAt end: Int, count: Int, into destination: UnsafeMutablePointer<Float>) {
        lock.lock()
        defer { lock.unlock() }
        let oldest = max(0, written - capacity)
        let clampedEnd = min(end, written)
        for k in 0..<count {
            let index = clampedEnd - count + k
            destination[k] = (index >= oldest && index >= 0) ? storage[index & mask] : 0
        }
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        storage.update(repeating: 0, count: capacity)
        written = 0
    }
}
