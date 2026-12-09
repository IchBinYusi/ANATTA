//
//  ProceduralSynthDSPTests.swift
//  AuraSonicTests
//
//  Renders every procedural voice through a real `AudioBufferList`, exactly as
//  `AVAudioSourceNode` would, and checks the output is finite, bounded,
//  audible, correctly flagged when silent, and responsive to lock-free
//  parameter updates.
//

import AVFoundation
import Foundation
import Testing
@testable import AuraSonic

/// Owns a deinterleaved Float32 `AudioBufferList` with `channels` buffers.
final class TestBufferList {
    let list: UnsafeMutableAudioBufferListPointer
    let frames: Int
    private var storage: [UnsafeMutablePointer<Float>] = []

    init(channels: Int, frames: Int) {
        self.frames = frames
        list = AudioBufferList.allocate(maximumBuffers: channels)
        for c in 0..<channels {
            let data = UnsafeMutablePointer<Float>.allocate(capacity: frames)
            data.initialize(repeating: .nan, count: frames) // garbage the kernel must overwrite
            storage.append(data)
            list[c] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames * MemoryLayout<Float>.size), mData: data)
        }
    }

    deinit {
        for data in storage { data.deallocate() }
        free(list.unsafeMutablePointer)
    }

    func channel(_ index: Int) -> [Float] {
        Array(UnsafeBufferPointer(start: storage[index], count: frames))
    }

    /// Renders one callback; returns the `isSilence` flag.
    @discardableResult
    func render(_ kernel: SynthKernel) -> Bool {
        var silence = ObjCBool(false)
        let status = kernel.render(isSilence: &silence, frameCount: AVAudioFrameCount(frames), bufferList: list.unsafeMutablePointer)
        precondition(status == noErr)
        return silence.boolValue
    }
}

@Suite("ProceduralSynthDSP")
struct ProceduralSynthDSPTests {
    static let sampleRate: Double = 48_000

    static func audibleParameters(for kind: SynthLayerKind) -> LayerParameters {
        var p = LayerParameters()
        p.gain = 0.8
        p.tone = 0.6
        p.texture = 0.5
        p.baseFrequency = 55
        p.pulseRate = 0.12
        p.masterLevel = 1
        p.gainRampSeconds = 0.005
        if kind == .crystalChimes {
            // Force an immediate strike cascade instead of waiting on the stochastic scheduler.
            p.strikeToken = 1
            p.strikeIntensity = 1
        }
        return p
    }

    static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        return (x.reduce(0) { $0 + $1 * $1 } / Float(x.count)).squareRoot()
    }

    @Test("Every voice renders finite, bounded, audible audio", arguments: SynthLayerKind.allCases)
    func voiceRenders(kind: SynthLayerKind) {
        let kernel = SynthKernel(kind: kind, sampleRate: Self.sampleRate, initial: Self.audibleParameters(for: kind))
        let buffers = TestBufferList(channels: 2, frames: 512)
        var left: [Float] = []
        var right: [Float] = []
        for _ in 0..<120 { // ≈ 1.28 s
            let silent = buffers.render(kernel)
            #expect(!silent)
            left += buffers.channel(0)
            right += buffers.channel(1)
        }
        #expect(left.allSatisfy { $0.isFinite })
        #expect(right.allSatisfy { $0.isFinite })
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
        #expect(peak <= 2.0, "\(kind) peaked at \(peak)")
        #expect(Self.rms(left) > 1e-4, "\(kind) should be audible")
        #expect(kernel.state.level.isFinite)
    }

    @Test("Mono voices duplicate their signal into every node channel")
    func monoDuplication() {
        let kernel = SynthKernel(kind: .subDrone, sampleRate: Self.sampleRate, initial: Self.audibleParameters(for: .subDrone))
        let buffers = TestBufferList(channels: 2, frames: 256)
        for _ in 0..<8 { buffers.render(kernel) }
        #expect(buffers.channel(0) == buffers.channel(1))
    }

    @Test("Binaural pulse carries an interaural phase difference")
    func binauralPhaseDifference() {
        var p = Self.audibleParameters(for: .binauralPulse)
        p.texture = 1 // 40 Hz beat
        let kernel = SynthKernel(kind: .binauralPulse, sampleRate: Self.sampleRate, initial: p)
        let buffers = TestBufferList(channels: 2, frames: 1024)
        for _ in 0..<12 { buffers.render(kernel) } // let the gain ramp and glides settle
        var left: [Float] = []
        var right: [Float] = []
        for _ in 0..<12 {
            buffers.render(kernel)
            left += buffers.channel(0)
            right += buffers.channel(1)
        }
        let maxDifference = zip(left, right).map { abs($0 - $1) }.max() ?? 0
        #expect(maxDifference > 0.01)
        // Correlation well below 1 → genuinely different L/R phase, not a copy.
        let dot = zip(left, right).reduce(Float(0)) { $0 + $1.0 * $1.1 }
        let correlation = dot / (Self.rms(left) * Self.rms(right) * Float(left.count))
        #expect(correlation < 0.98)
        #expect(SynthLayerKind.binauralPulse.isStereo)
    }

    @Test("A muted voice flags silence and writes zeros")
    func mutedSilence() {
        var p = Self.audibleParameters(for: .celestialPad)
        p.isMuted = true
        let kernel = SynthKernel(kind: .celestialPad, sampleRate: Self.sampleRate, initial: p)
        let buffers = TestBufferList(channels: 2, frames: 512)
        #expect(buffers.render(kernel))
        #expect(buffers.channel(0).allSatisfy { $0 == 0 })
        #expect(buffers.channel(1).allSatisfy { $0 == 0 })
        #expect(kernel.state.level == 0)
    }

    @Test("Zero master level (engine stopped) is silent too")
    func masterFadeSilence() {
        var p = Self.audibleParameters(for: .atmosphere)
        p.masterLevel = 0
        let kernel = SynthKernel(kind: .atmosphere, sampleRate: Self.sampleRate, initial: p)
        let buffers = TestBufferList(channels: 2, frames: 256)
        #expect(buffers.render(kernel))
    }

    @Test("Muting fades out and then reports silence")
    func muteFadeOut() {
        let kernel = SynthKernel(kind: .subDrone, sampleRate: Self.sampleRate, initial: Self.audibleParameters(for: .subDrone))
        let buffers = TestBufferList(channels: 1, frames: 512)
        for _ in 0..<20 { #expect(!buffers.render(kernel)) }
        kernel.state.update { $0.isMuted = true }
        var flagged = false
        for _ in 0..<200 where !flagged { flagged = buffers.render(kernel) }
        #expect(flagged, "voice should settle to flagged silence after muting")
    }

    @Test("Parameter updates are visible and safe while rendering on another thread")
    func lockFreeUpdates() async {
        let kernel = SynthKernel(kind: .crystalChimes, sampleRate: Self.sampleRate, initial: Self.audibleParameters(for: .crystalChimes))
        kernel.state.update { $0.gain = 0.2 }
        #expect(kernel.state.current.gain == 0.2)

        let renderer = Task.detached {
            let buffers = TestBufferList(channels: 2, frames: 256)
            var finite = true
            for _ in 0..<400 {
                buffers.render(kernel)
                finite = finite && buffers.channel(0).allSatisfy { $0.isFinite }
            }
            return finite
        }
        for i in 0..<2_000 {
            let value = Float(i % 100) / 100
            kernel.state.update {
                $0.tone = value
                $0.texture = 1 - value
            }
        }
        kernel.state.update { $0.tone = 0.42 }
        let finite = await renderer.value
        #expect(finite)
        #expect(kernel.state.current.tone == 0.42)
    }

    @Test("Preset layers map onto engine parameters")
    func parametersFromLayer() throws {
        let preset = SoundscapePreset.neuralFocus
        let layer = try #require(preset.layer(for: .binauralPulse))
        let p = LayerParameters(layer: layer, preset: preset)
        #expect(p.gain == layer.gain)
        #expect(p.texture == layer.texture)
        #expect(p.baseFrequency == preset.baseFrequency)
        #expect(abs(p.pulseRate - Float(preset.bpmPulse / 60)) < 1e-6)
        #expect(p.pan == layer.position.stereoPan)
    }
}
