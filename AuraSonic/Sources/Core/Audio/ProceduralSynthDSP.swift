//
//  ProceduralSynthDSP.swift
//  AuraSonic
//
//  Real-time procedural synthesis for every `SynthLayerKind`.
//
//  Real-time contract (enforced by construction):
//  • No allocation, no Objective-C messaging, no actor hops, no blocking locks
//    inside `render`. All buffers/voice pools are allocated in `init`.
//  • Parameters arrive through `LayerRenderState`: the main actor writes with a
//    short critical section; the render thread only *tries* the lock once per
//    callback (`withLockIfAvailable`) and keeps its previous snapshot when the
//    lock is contended. No lock is ever held across a DSP loop.
//  • Every user-facing parameter is smoothed (gain, tone, frequency glide,
//    resonance) so edits are click-free.
//

import AudioToolbox
import AVFoundation
import Foundation
import os

// MARK: - Parameters

/// Snapshot of everything a voice needs for one render callback.
public struct LayerParameters: Sendable, Equatable {
    public var gain: Float = 0.5
    public var tone: Float = 0.5
    public var texture: Float = 0.5
    public var isMuted: Bool = false
    /// Root frequency (Hz) shared by tonal layers.
    public var baseFrequency: Float = 55
    /// Breathing / pulse rate in Hz (preset BPM / 60).
    public var pulseRate: Float = 0.1
    /// Constant-power pan for stereo (HRTF-bypassing) layers, `-1...1`.
    public var pan: Float = 0
    /// Sustained resonance while the user holds the orb, `0...1`.
    public var resonanceHold: Float = 0
    /// Incremented on each orb tap; voices react on change.
    public var strikeToken: UInt32 = 0
    public var strikeIntensity: Float = 0
    /// Engine-level fade (start/stop), `0...1`.
    public var masterLevel: Float = 0
    /// Time constant of the gain smoother. Long for preset crossfades, short
    /// for slider edits.
    public var gainRampSeconds: Float = 0.08

    public init() {}

    public init(layer: SoundLayerConfig, preset: SoundscapePreset) {
        self.init()
        apply(layer: layer, preset: preset)
    }

    public mutating func apply(layer: SoundLayerConfig, preset: SoundscapePreset) {
        gain = layer.gain
        tone = layer.tone
        texture = layer.texture
        isMuted = layer.isMuted
        pan = layer.position.stereoPan
        baseFrequency = preset.baseFrequency
        pulseRate = preset.pulseHz
    }

    /// Final linear gain target after mute & master fade.
    @inline(__always) var targetGain: Float { isMuted ? 0 : gain * masterLevel }
}

/// Lock-protected bridge between the main actor (writer) and the audio render
/// thread (reader), plus a level meter flowing the other way.
public final class LayerRenderState: Sendable {
    private let parameters: OSAllocatedUnfairLock<LayerParameters>
    private let meter: OSAllocatedUnfairLock<Float>

    public init(_ initial: LayerParameters = LayerParameters()) {
        parameters = OSAllocatedUnfairLock(initialState: initial)
        meter = OSAllocatedUnfairLock(initialState: 0)
    }

    /// Main-actor side: mutate parameters inside a tiny critical section.
    public func update(_ transform: @Sendable (inout LayerParameters) -> Void) {
        parameters.withLock { transform(&$0) }
    }

    /// Full snapshot (blocking; for non-real-time callers).
    public var current: LayerParameters { parameters.withLock { $0 } }

    /// Render-thread side: never blocks. `nil` when the writer holds the lock.
    @inline(__always)
    func trySnapshot() -> LayerParameters? {
        parameters.withLockIfAvailable { $0 }
    }

    /// Render-thread side: publish the post-gain RMS of the last block.
    @inline(__always)
    func publishLevel(_ level: Float) {
        _ = meter.withLockIfAvailable { $0 = level }
    }

    /// Main-actor side: latest layer RMS (0...~1).
    public var level: Float { meter.withLock { $0 } }
}

// MARK: - DSP Primitives

let twoPi: Float = 2 * .pi

/// xorshift32 — deterministic, allocation-free white noise / randomness.
struct XorShiftRNG {
    private var state: UInt32
    init(seed: UInt32) { state = seed == 0 ? 0x9E37_79B9 : seed }

    @inline(__always) mutating func next() -> UInt32 {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return state
    }

    /// Uniform `0..<1`.
    @inline(__always) mutating func unit() -> Float { Float(next() >> 8) * (1.0 / 16_777_216.0) }
    /// Uniform `-1..<1`.
    @inline(__always) mutating func bipolar() -> Float { unit() * 2 - 1 }
    @inline(__always) mutating func range(_ lo: Float, _ hi: Float) -> Float { lo + (hi - lo) * unit() }
}

/// Wrapping phase accumulator in `0..<1`.
@inline(__always) func advance(_ phase: inout Float, _ increment: Float) {
    phase += increment
    if phase >= 1 { phase -= floorf(phase) }
}

@inline(__always) func sine(_ phase: Float) -> Float { sinf(twoPi * phase) }

/// Naive triangle (aliasing is negligible: harmonics fall at 12 dB/oct).
@inline(__always) func triangle(_ phase: Float) -> Float { 4 * fabsf(phase - 0.5) - 1 }

/// One-pole exponential smoother ("click-free parameter ramp").
struct Smoother {
    var value: Float
    init(_ value: Float) { self.value = value }

    @inline(__always) mutating func step(_ target: Float, _ coefficient: Float) -> Float {
        value += (target - value) * coefficient
        return value
    }

    /// Per-sample coefficient for a time constant `seconds`.
    static func coefficient(seconds: Float, sampleRate: Float) -> Float {
        guard seconds > 0 else { return 1 }
        return 1 - expf(-1 / (seconds * sampleRate))
    }
}

/// One-pole low-pass filter.
struct OnePoleLowPass {
    var z: Float = 0
    @inline(__always) mutating func process(_ x: Float, _ a: Float) -> Float {
        z += a * (x - z)
        return z
    }

    static func coefficient(cutoff: Float, sampleRate: Float) -> Float {
        let fc = min(max(cutoff, 5), sampleRate * 0.45)
        return 1 - expf(-twoPi * fc / sampleRate)
    }
}

/// Paul Kellet's refined pink-noise filter (−3 dB/oct, accurate to ±0.05 dB).
struct PinkNoise {
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0
    private var b4: Float = 0, b5: Float = 0, b6: Float = 0

    @inline(__always) mutating func process(_ white: Float) -> Float {
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        let out = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        return out * 0.11
    }
}

/// Leaky-integrator brown (red) noise (−6 dB/oct).
struct BrownNoise {
    private var z: Float = 0
    @inline(__always) mutating func process(_ white: Float) -> Float {
        z = (z + 0.02 * white) / 1.02
        return z * 3.5
    }
}

/// Zavalishin topology-preserving state-variable filter.
struct StateVariableFilter {
    private var ic1: Float = 0, ic2: Float = 0
    private var a1: Float = 1, a2: Float = 0, a3: Float = 0, k: Float = 1.4

    mutating func configure(cutoff: Float, q: Float, sampleRate: Float) {
        let fc = min(max(cutoff, 10), sampleRate * 0.45)
        let g = tanf(.pi * fc / sampleRate)
        k = 1 / max(q, 0.05)
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    /// Returns `(low, band, high)`.
    @inline(__always) mutating func process(_ x: Float) -> (low: Float, band: Float, high: Float) {
        let v3 = x - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return (v2, v1, x - k * v1 - v2)
    }
}

/// Hold + strike envelope driving the "resonance pulse" across all voices.
struct ResonanceEnvelope {
    private var hold = Smoother(0)
    private var strike: Float = 0
    private var lastToken: UInt32 = 0
    private var holdCoeff: Float = 0
    private var strikeDecay: Float = 0

    init(sampleRate: Float) {
        holdCoeff = Smoother.coefficient(seconds: 0.35, sampleRate: sampleRate)
        strikeDecay = expf(-1 / (1.4 * sampleRate))
    }

    /// Call once per block. Returns `true` when a new strike arrived.
    mutating func begin(_ p: LayerParameters) -> Bool {
        guard p.strikeToken != lastToken else { return false }
        lastToken = p.strikeToken
        strike = max(strike, min(max(p.strikeIntensity, 0), 1))
        return true
    }

    @inline(__always) mutating func next(_ holdTarget: Float) -> Float {
        strike *= strikeDecay
        return max(hold.step(holdTarget, holdCoeff), strike)
    }
}

@inline(__always) func softClip(_ x: Float) -> Float {
    // Smooth cubic saturation, unity slope at 0, saturates at ±1.
    let c = min(max(x, -1.5), 1.5)
    return c - (c * c * c) / 6.75
}

// MARK: - Generator protocol

/// A block renderer for one layer. Implementations are single-threaded:
/// exactly one thread renders a given generator at any moment.
protocol SynthGenerator: AnyObject {
    /// Writes `frames` samples. `right` is non-nil only for stereo generators.
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, params: LayerParameters)
}

// MARK: - Sub Drone

/// Warm resonant sub-bass: fundamental + detuned twin, sub-octave, fifth,
/// octave and tone-controlled upper partials, gentle breathing and saturation.
final class SubDroneGenerator: SynthGenerator {
    private let sr: Float
    private var p1: Float = 0, p2: Float = 0.31, pSub: Float = 0.12, pFifth: Float = 0.57
    private var pOct: Float = 0.83, p3: Float = 0.4, pShim1: Float = 0.2, pShim2: Float = 0.66
    private var breath: Float = 0
    private var freq: Smoother
    private var tone = Smoother(0.5)
    private var lowpass = OnePoleLowPass()
    private var resonance: ResonanceEnvelope
    private let glideCoeff: Float
    private let toneCoeff: Float

    init(sampleRate: Double) {
        sr = Float(sampleRate)
        freq = Smoother(55)
        resonance = ResonanceEnvelope(sampleRate: Float(sampleRate))
        glideCoeff = Smoother.coefficient(seconds: 0.6, sampleRate: Float(sampleRate))
        toneCoeff = Smoother.coefficient(seconds: 0.05, sampleRate: Float(sampleRate))
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, params p: LayerParameters) {
        _ = resonance.begin(p)
        let inv = 1 / sr
        let breathInc = max(p.pulseRate, 0.02) * 0.5 * inv
        let spread = p.texture
        var lpCoeff = OnePoleLowPass.coefficient(cutoff: 140 + tone.value * 2200, sampleRate: sr)

        for i in 0..<frames {
            let f0 = freq.step(p.baseFrequency, glideCoeff)
            let t = tone.step(p.tone, toneCoeff)
            let res = resonance.next(p.resonanceHold)
            if i & 31 == 0 {
                lpCoeff = OnePoleLowPass.coefficient(cutoff: 140 + t * 2200 + res * 2600, sampleRate: sr)
            }

            advance(&p1, f0 * inv)
            advance(&p2, f0 * (1.0035 + spread * 0.004) * inv)
            advance(&pSub, f0 * 0.5 * inv)
            advance(&pFifth, f0 * 1.5 * inv)
            advance(&pOct, f0 * 2.0 * inv)
            advance(&p3, f0 * 3.0 * inv)
            advance(&pShim1, f0 * 4.0 * inv)
            advance(&pShim2, f0 * 6.02 * inv)
            advance(&breath, breathInc)

            let fundamental = sine(p1) + 0.55 * sine(p2)
            let sub = sine(pSub) * 0.38 * (1 - t * 0.5)
            let fifth = sine(pFifth) * (0.16 + spread * 0.14)
            let octave = sine(pOct) * (0.22 + t * 0.25)
            let third = sine(p3) * t * (0.10 + spread * 0.12)
            let shimmer = (sine(pShim1) + 0.6 * sine(pShim2)) * res * 0.22
            let breathing = 0.84 + 0.16 * sine(breath)

            let raw = (fundamental + sub + fifth + octave + third + shimmer) * 0.42 * breathing
            left[i] = lowpass.process(softClip(raw * 1.25), lpCoeff) * 0.62
        }
    }
}

// MARK: - Celestial Pad

/// Four-note detuned triangle/sine chord through a slowly swept SVF, each
/// note swelling on its own LFO so the chord continuously evolves.
final class CelestialPadGenerator: SynthGenerator {
    private static let noteCount = 4
    private let sr: Float
    private var phasesA: (Float, Float, Float, Float) = (0, 0.25, 0.5, 0.75)
    private var phasesB: (Float, Float, Float, Float) = (0.1, 0.6, 0.35, 0.9)
    private var swell: (Float, Float, Float, Float) = (0, 0.21, 0.47, 0.73)
    private var lfo1: Float = 0, lfo2: Float = 0.4
    private var freq: Smoother
    private var tone = Smoother(0.5)
    private var filter = StateVariableFilter()
    private var resonance: ResonanceEnvelope
    private let glideCoeff: Float
    private let toneCoeff: Float

    init(sampleRate: Double) {
        sr = Float(sampleRate)
        freq = Smoother(220)
        resonance = ResonanceEnvelope(sampleRate: Float(sampleRate))
        glideCoeff = Smoother.coefficient(seconds: 0.9, sampleRate: Float(sampleRate))
        toneCoeff = Smoother.coefficient(seconds: 0.08, sampleRate: Float(sampleRate))
        filter.configure(cutoff: 900, q: 0.9, sampleRate: sr)
    }

    /// Chord voicing (ratios over the pad root) chosen by `texture`.
    private static func chord(_ texture: Float) -> (Float, Float, Float, Float) {
        switch texture {
        case ..<0.34: (1, 1.2, 1.5, 1.8)          // minor 7th — nocturnal
        case ..<0.67: (1, 1.125, 1.5, 2.25)       // add9 / open fifths — floating
        default: (1, 1.25, 1.5, 1.875)            // major 7th — luminous
        }
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, params p: LayerParameters) {
        _ = resonance.begin(p)
        let inv = 1 / sr
        let ratios = Self.chord(p.texture)
        let lfo1Inc: Float = 0.045 * inv
        let lfo2Inc: Float = 0.13 * inv
        let swellBase = max(p.pulseRate, 0.03) * 0.35 * inv
        let detuneA: Float = 1.0042, detuneB: Float = 0.9963

        for i in 0..<frames {
            let root = freq.step(p.baseFrequency * 4, glideCoeff)
            let t = tone.step(p.tone, toneCoeff)
            let res = resonance.next(p.resonanceHold)

            advance(&lfo1, lfo1Inc)
            advance(&lfo2, lfo2Inc)
            if i & 15 == 0 {
                let sweep = 0.62 + 0.38 * sine(lfo1)
                let wobble = 1 + 0.12 * sine(lfo2)
                let cutoff = (260 + powf(t, 1.5) * 3400 * sweep * wobble) + res * 2800
                filter.configure(cutoff: cutoff, q: 0.85 + res * 2.2, sampleRate: sr)
            }

            let f0 = root * ratios.0 * inv, f1 = root * ratios.1 * inv
            let f2 = root * ratios.2 * inv, f3 = root * ratios.3 * inv
            advance(&phasesA.0, f0 * detuneA); advance(&phasesB.0, f0 * detuneB)
            advance(&phasesA.1, f1 * detuneA); advance(&phasesB.1, f1 * detuneB)
            advance(&phasesA.2, f2 * detuneA); advance(&phasesB.2, f2 * detuneB)
            advance(&phasesA.3, f3 * detuneA); advance(&phasesB.3, f3 * detuneB)
            advance(&swell.0, swellBase * 1.00)
            advance(&swell.1, swellBase * 0.77)
            advance(&swell.2, swellBase * 1.31)
            advance(&swell.3, swellBase * 0.59)

            let n0 = (triangle(phasesA.0) + sine(phasesB.0)) * (0.72 + 0.28 * sine(swell.0))
            let n1 = (triangle(phasesA.1) + sine(phasesB.1)) * (0.62 + 0.38 * sine(swell.1))
            let n2 = (triangle(phasesA.2) + sine(phasesB.2)) * (0.62 + 0.38 * sine(swell.2))
            let n3 = (triangle(phasesA.3) + sine(phasesB.3)) * (0.50 + 0.50 * sine(swell.3))
            let mix = (n0 + n1 * 0.85 + n2 * 0.8 + n3 * 0.6) * 0.16

            let lp = filter.process(mix).low
            left[i] = softClip(lp * 1.4) * 0.55
        }
    }
}

// MARK: - Atmosphere

/// Pink/brown noise sculpted by `texture`: 0 = ocean swell, 0.5 = rainfall
/// (hiss + stochastic droplets), 1 = wind (wandering resonant band-pass).
final class AtmosphereGenerator: SynthGenerator {
    private let sr: Float
    private var rng: XorShiftRNG
    private var pink = PinkNoise()
    private var brown = BrownNoise()
    private var oceanLP = OnePoleLowPass()
    private var rainHP = OnePoleLowPass()
    private var toneLP = OnePoleLowPass()
    private var dropFilter = StateVariableFilter()
    private var windFilter = StateVariableFilter()
    private var dropEnvelope: Float = 0
    private var dropDecay: Float = 0
    private var swellPhase: Float = 0
    private var windPhase1: Float = 0.3, windPhase2: Float = 0.7, gustPhase: Float = 0.1
    private var tone = Smoother(0.5)
    private var texture = Smoother(0.5)
    private var resonance: ResonanceEnvelope
    private let toneCoeff: Float
    private let textureCoeff: Float
    private var oceanCoeff: Float = 0.01
    private var toneCoeffLP: Float = 0.2
    private let rainHPCoeff: Float

    init(sampleRate: Double, seed: UInt32) {
        sr = Float(sampleRate)
        rng = XorShiftRNG(seed: seed)
        resonance = ResonanceEnvelope(sampleRate: Float(sampleRate))
        toneCoeff = Smoother.coefficient(seconds: 0.08, sampleRate: Float(sampleRate))
        textureCoeff = Smoother.coefficient(seconds: 0.5, sampleRate: Float(sampleRate))
        dropDecay = expf(-1 / (0.014 * Float(sampleRate)))
        rainHPCoeff = OnePoleLowPass.coefficient(cutoff: 420, sampleRate: Float(sampleRate))
        dropFilter.configure(cutoff: 3000, q: 4, sampleRate: sr)
        windFilter.configure(cutoff: 600, q: 2.5, sampleRate: sr)
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, params p: LayerParameters) {
        _ = resonance.begin(p)
        let inv = 1 / sr
        let swellInc = (0.07 + max(p.pulseRate, 0) * 0.15) * inv
        let wind1Inc: Float = 0.031 * inv, wind2Inc: Float = 0.083 * inv, gustInc: Float = 0.17 * inv

        for i in 0..<frames {
            let t = tone.step(p.tone, toneCoeff)
            let tex = texture.step(p.texture, textureCoeff)
            let res = resonance.next(p.resonanceHold)

            let ocean = max(0, 1 - tex * 2)
            let rain = max(0, 1 - fabsf(tex - 0.5) * 2)
            let wind = max(0, tex * 2 - 1)

            advance(&swellPhase, swellInc)
            advance(&windPhase1, wind1Inc)
            advance(&windPhase2, wind2Inc)
            advance(&gustPhase, gustInc)
            let swellShape = 0.5 + 0.5 * sine(swellPhase)
            let swell = 0.30 + 0.70 * swellShape * swellShape

            if i & 31 == 0 {
                oceanCoeff = OnePoleLowPass.coefficient(cutoff: 180 + swell * (500 + t * 900), sampleRate: sr)
                toneCoeffLP = OnePoleLowPass.coefficient(cutoff: 900 + t * 9500 + res * 4000, sampleRate: sr)
                let wander = (0.5 + 0.5 * sine(windPhase1)) * (0.6 + 0.4 * sine(windPhase2))
                windFilter.configure(cutoff: 260 + wander * 1300 + t * 700, q: 2.2 + res * 3, sampleRate: sr)
            }

            let white = rng.bipolar()
            let pinkSample = pink.process(white)
            let brownSample = brown.process(white)

            var out: Float = 0
            if ocean > 0 {
                out += oceanLP.process(brownSample, oceanCoeff) * swell * ocean * 1.6
            }
            if rain > 0 {
                let hiss = pinkSample - rainHP.process(pinkSample, rainHPCoeff)
                // Stochastic droplets: Poisson-ish triggering, rate scales with tone.
                let dropRate = (16 + t * 46) * inv
                if rng.unit() < dropRate {
                    dropEnvelope = max(dropEnvelope, rng.range(0.35, 1))
                    dropFilter.configure(cutoff: rng.range(1400, 6200), q: rng.range(3, 9), sampleRate: sr)
                }
                dropEnvelope *= dropDecay
                let drop = dropFilter.process(white).band * dropEnvelope * 2.2
                out += (hiss * 0.55 + drop) * rain
            }
            if wind > 0 {
                let gust = 0.45 + 0.55 * (0.5 + 0.5 * sine(gustPhase)) * (0.5 + 0.5 * sine(windPhase2))
                out += windFilter.process(pinkSample * 2.4).band * gust * wind * 1.4
            }

            left[i] = softClip(toneLP.process(out, toneCoeffLP) * 1.1) * 0.6
        }
    }
}

// MARK: - Crystal Chimes

/// Stochastic pentatonic FM bells with inharmonic partials and a feedback
/// echo for glassy sparkle. Orb strikes trigger a short arpeggiated cascade.
final class CrystalChimesGenerator: SynthGenerator {
    struct Bell {
        var carrierPhase: Float = 0
        var modPhase: Float = 0
        var partialPhase: Float = 0
        var carrierInc: Float = 0
        var modInc: Float = 0
        var partialInc: Float = 0
        var amplitude: Float = 0
        var attack: Float = 1
        var decay: Float = 1
        var index: Float = 0
        var indexDecay: Float = 1
        var partialAmp: Float = 0
        var partialDecay: Float = 1
    }

    private static let voiceCount = 8
    private static let pentatonic: (Float, Float, Float, Float, Float) = (1, 1.125, 1.25, 1.5, 1.6667)

    private let sr: Float
    private var rng: XorShiftRNG
    private let bells: UnsafeMutablePointer<Bell>
    private var nextVoice = 0
    private var pendingStrikes = 0
    private var strikeCountdown = 0
    private var strikeIntensity: Float = 0
    private var tone = Smoother(0.5)
    private var resonance: ResonanceEnvelope
    private var toneLP = OnePoleLowPass()
    private let toneCoeff: Float
    private let attackInc: Float
    // Feedback echo
    private let delayLine: UnsafeMutablePointer<Float>
    private let delayLength: Int
    private var delayIndex = 0
    private var delayDamp = OnePoleLowPass()

    init(sampleRate: Double, seed: UInt32) {
        sr = Float(sampleRate)
        rng = XorShiftRNG(seed: seed)
        resonance = ResonanceEnvelope(sampleRate: Float(sampleRate))
        toneCoeff = Smoother.coefficient(seconds: 0.08, sampleRate: Float(sampleRate))
        attackInc = 1 / (0.004 * Float(sampleRate))
        bells = .allocate(capacity: Self.voiceCount)
        bells.initialize(repeating: Bell(), count: Self.voiceCount)
        delayLength = max(1, Int(0.37 * sampleRate))
        delayLine = .allocate(capacity: delayLength)
        delayLine.initialize(repeating: 0, count: delayLength)
    }

    deinit {
        bells.deinitialize(count: Self.voiceCount)
        bells.deallocate()
        delayLine.deinitialize(count: delayLength)
        delayLine.deallocate()
    }

    private func degreeRatio(_ degree: Int) -> Float {
        switch degree {
        case 0: Self.pentatonic.0
        case 1: Self.pentatonic.1
        case 2: Self.pentatonic.2
        case 3: Self.pentatonic.3
        default: Self.pentatonic.4
        }
    }

    private func strike(base: Float, tone: Float, velocity: Float) {
        let degree = Int(rng.unit() * 5) % 5
        let octaveRoll = rng.unit() + tone * 0.7
        let octave: Float = octaveRoll < 0.55 ? 8 : (octaveRoll < 1.15 ? 16 : 32)
        let frequency = min(base * octave * degreeRatio(degree), sr * 0.2)
        let decaySeconds = rng.range(1.8, 4.2) * (octave > 16 ? 0.7 : 1)

        var bell = Bell()
        bell.carrierInc = frequency / sr
        let ratio: Float = rng.unit() < 0.5 ? 3.5 : 1.4
        bell.modInc = frequency * ratio / sr
        bell.partialInc = frequency * 2.756 / sr
        bell.amplitude = velocity
        bell.attack = 0
        bell.decay = expf(-1 / (decaySeconds * sr))
        bell.index = 2.2 + tone * 2.5
        bell.indexDecay = expf(-1 / (0.35 * sr))
        bell.partialAmp = 0.35 * velocity
        bell.partialDecay = expf(-1 / (0.6 * sr))
        bells[nextVoice] = bell
        nextVoice = (nextVoice + 1) % Self.voiceCount
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, params p: LayerParameters) {
        if resonance.begin(p) {
            pendingStrikes = 3 + Int(p.strikeIntensity * 3)
            strikeIntensity = max(0.4, p.strikeIntensity)
            strikeCountdown = 0
        }
        let inv = 1 / sr
        let base = max(p.baseFrequency, 20)
        var toneCoeffLP = OnePoleLowPass.coefficient(cutoff: 2500 + tone.value * 12000, sampleRate: sr)
        let dampCoeff = OnePoleLowPass.coefficient(cutoff: 5200, sampleRate: sr)

        for i in 0..<frames {
            let t = tone.step(p.tone, toneCoeff)
            let res = resonance.next(p.resonanceHold)
            if i & 63 == 0 {
                toneCoeffLP = OnePoleLowPass.coefficient(cutoff: 2500 + t * 12000, sampleRate: sr)
            }

            // Stochastic sparkle (events per second).
            let density = 0.22 + p.texture * 1.6 + res * 3.5
            if rng.unit() < density * inv {
                strike(base: base, tone: t, velocity: rng.range(0.35, 0.85))
            }
            // Orb strike cascade.
            if pendingStrikes > 0 {
                if strikeCountdown <= 0 {
                    strike(base: base, tone: max(t, 0.5), velocity: strikeIntensity * rng.range(0.6, 1))
                    pendingStrikes -= 1
                    strikeCountdown = Int(rng.range(0.05, 0.13) * sr)
                } else {
                    strikeCountdown -= 1
                }
            }

            var sum: Float = 0
            for v in 0..<Self.voiceCount {
                if bells[v].amplitude < 1e-5 { continue }
                var b = bells[v]
                advance(&b.carrierPhase, b.carrierInc)
                advance(&b.modPhase, b.modInc)
                advance(&b.partialPhase, b.partialInc)
                if b.attack < 1 { b.attack = min(1, b.attack + attackInc) }
                let modulator = b.index * sine(b.modPhase)
                let carrier = sinf(twoPi * b.carrierPhase + modulator)
                let partial = sine(b.partialPhase) * b.partialAmp
                sum += (carrier * b.amplitude + partial) * b.attack
                b.amplitude *= b.decay
                b.index *= b.indexDecay
                b.partialAmp *= b.partialDecay
                bells[v] = b
            }

            let dry = toneLP.process(sum * 0.3, toneCoeffLP)
            // Damped feedback echo — spacious, glassy tails.
            let delayed = delayLine[delayIndex]
            delayLine[delayIndex] = dry + delayDamp.process(delayed, dampCoeff) * (0.38 + res * 0.2)
            delayIndex += 1
            if delayIndex >= delayLength { delayIndex = 0 }

            left[i] = softClip((dry + delayed * 0.45) * 1.2) * 0.7
        }
    }
}

// MARK: - Binaural Pulse

/// True stereo: left carrier `fc`, right carrier `fc + beat` (beat 4…40 Hz by
/// texture), slow interaural phase drift, soft isochronic breathing envelope
/// and constant-power pan. Bypasses HRTF so the ears receive clean channels.
final class BinauralPulseGenerator: SynthGenerator {
    private let sr: Float
    private var phaseL: Float = 0, phaseR: Float = 0.25
    private var harmonicL: Float = 0, harmonicR: Float = 0.5
    private var breath: Float = 0
    private var drift: Float = 0
    private var carrier: Smoother
    private var beat = Smoother(10)
    private var tone = Smoother(0.5)
    private var pan = Smoother(0)
    private var resonance: ResonanceEnvelope
    private let glideCoeff: Float
    private let paramCoeff: Float

    init(sampleRate: Double) {
        sr = Float(sampleRate)
        carrier = Smoother(200)
        resonance = ResonanceEnvelope(sampleRate: Float(sampleRate))
        glideCoeff = Smoother.coefficient(seconds: 0.8, sampleRate: Float(sampleRate))
        paramCoeff = Smoother.coefficient(seconds: 0.1, sampleRate: Float(sampleRate))
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, params p: LayerParameters) {
        _ = resonance.begin(p)
        let inv = 1 / sr
        let carrierTarget = min(max(p.baseFrequency * 2, 90), 320) + p.tone * 60
        let beatTarget = 4 + p.texture * 36
        let breathInc = max(p.pulseRate, 0.02) * inv
        let driftInc: Float = 0.021 * inv

        for i in 0..<frames {
            let fc = carrier.step(carrierTarget, glideCoeff)
            let fb = beat.step(beatTarget, paramCoeff)
            let t = tone.step(p.tone, paramCoeff)
            let pn = pan.step(p.pan, paramCoeff)
            let res = resonance.next(p.resonanceHold)

            advance(&phaseL, fc * inv)
            advance(&phaseR, (fc + fb) * inv)
            advance(&harmonicL, fc * 2 * inv)
            advance(&harmonicR, (fc + fb) * 2 * inv)
            advance(&breath, breathInc)
            advance(&drift, driftInc)

            let offset = 0.08 * sine(drift) // slow interaural phase drift
            let envelope = 0.62 + 0.38 * (0.5 + 0.5 * sine(breath))
            let harmonicGain = t * 0.22 + res * 0.2
            var l = sine(phaseL + offset) + sine(harmonicL) * harmonicGain
            var r = sine(phaseR - offset) + sine(harmonicR) * harmonicGain
            l *= envelope * 0.28
            r *= envelope * 0.28

            // Constant-power pan normalized to unity at center.
            let angle = (pn + 1) * (.pi / 4)
            let gl = cosf(angle) * 1.41421356
            let gr = sinf(angle) * 1.41421356
            left[i] = l * gl
            if let right { right[i] = r * gr } else { left[i] = (l * gl + r * gr) * 0.5 }
        }
    }
}

// MARK: - Kernel

/// Owns one generator, its parameter bridge, smoothing of the final gain and
/// metering. Shared between the main actor (owner) and the render thread
/// (exclusive renderer) — hence `@unchecked Sendable`: the generator state is
/// only touched by whichever single thread is rendering (the AVAudioEngine
/// render thread, or the main-actor synthetic preview when the engine is
/// stopped), and all cross-thread communication goes through `LayerRenderState`.
public final class SynthKernel: @unchecked Sendable {
    public static let maxChunk = 1024

    public let kind: SynthLayerKind
    public let state: LayerRenderState
    public let sampleRate: Double
    public var isStereo: Bool { kind.isStereo }

    private let generator: any SynthGenerator
    private var params: LayerParameters
    private var currentGain: Float = 0
    private let scratchLeft: UnsafeMutablePointer<Float>
    private let scratchRight: UnsafeMutablePointer<Float>
    /// Byte offset of `AudioBufferList.mBuffers`, resolved in `init` so the
    /// render thread never triggers lazy global initialization.
    private let buffersOffset: Int

    public init(kind: SynthLayerKind, sampleRate: Double, initial: LayerParameters = LayerParameters()) {
        self.kind = kind
        self.sampleRate = sampleRate
        self.state = LayerRenderState(initial)
        self.params = initial
        let seed = UInt32(0xA5A5_1234) &+ UInt32(kind.index) &* 0x9E37_79B9
        switch kind {
        case .subDrone: generator = SubDroneGenerator(sampleRate: sampleRate)
        case .celestialPad: generator = CelestialPadGenerator(sampleRate: sampleRate)
        case .atmosphere: generator = AtmosphereGenerator(sampleRate: sampleRate, seed: seed)
        case .crystalChimes: generator = CrystalChimesGenerator(sampleRate: sampleRate, seed: seed)
        case .binauralPulse: generator = BinauralPulseGenerator(sampleRate: sampleRate)
        }
        buffersOffset = MemoryLayout<AudioBufferList>.offset(of: \AudioBufferList.mBuffers) ?? 8
        scratchLeft = .allocate(capacity: Self.maxChunk)
        scratchLeft.initialize(repeating: 0, count: Self.maxChunk)
        scratchRight = .allocate(capacity: Self.maxChunk)
        scratchRight.initialize(repeating: 0, count: Self.maxChunk)
    }

    deinit {
        scratchLeft.deinitialize(count: Self.maxChunk)
        scratchLeft.deallocate()
        scratchRight.deinitialize(count: Self.maxChunk)
        scratchRight.deallocate()
    }

    /// `AVAudioSourceNode` render entry point (audio render thread).
    @inline(__always)
    public func render(isSilence: UnsafeMutablePointer<ObjCBool>, frameCount: AVAudioFrameCount, bufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        // Walk the variable-length AudioBufferList directly (no overlay types,
        // no allocation): `mBuffers` is a C flexible array of `AudioBuffer`.
        let bufferCount = Int(bufferList.pointee.mNumberBuffers)
        let buffers = UnsafeMutableRawPointer(bufferList)
            .advanced(by: buffersOffset)
            .assumingMemoryBound(to: AudioBuffer.self)
        let frames = Int(frameCount)
        guard bufferCount > 0, let leftRaw = buffers[0].mData else { return noErr }
        let left = leftRaw.assumingMemoryBound(to: Float.self)
        let right: UnsafeMutablePointer<Float>? = bufferCount > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil

        let produced = renderBlock(left: left, right: right, frames: frames)
        if !produced {
            isSilence.pointee = true
        }
        return noErr
    }

    /// Mixes this layer (downmixed to mono) into `destination`. Used by the
    /// deterministic synthetic preview driver when no audio hardware runs.
    public func accumulateMono(into destination: UnsafeMutablePointer<Float>, frames: Int) {
        var offset = 0
        while offset < frames {
            let n = min(Self.maxChunk, frames - offset)
            _ = renderBlock(left: scratchLeft, right: isStereo ? scratchRight : nil, frames: n)
            if isStereo {
                for i in 0..<n { destination[offset + i] += (scratchLeft[i] + scratchRight[i]) * 0.5 }
            } else {
                for i in 0..<n { destination[offset + i] += scratchLeft[i] }
            }
            offset += n
        }
    }

    /// Renders `frames` into the given channel pointers. Returns `false` when
    /// the block is pure silence (layer faded out) so the node can flag it.
    private func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int) -> Bool {
        if let snapshot = state.trySnapshot() { params = snapshot }
        let p = params
        let target = p.targetGain
        let sr = Float(sampleRate)

        // Fully faded and staying silent: skip synthesis.
        if target == 0 && currentGain < 1e-5 {
            currentGain = 0
            left.update(repeating: 0, count: frames)
            right?.update(repeating: 0, count: frames)
            state.publishLevel(0)
            return false
        }

        let coeff = Smoother.coefficient(seconds: max(p.gainRampSeconds, 0.005), sampleRate: sr)
        var sumSquares: Float = 0
        var offset = 0
        while offset < frames {
            let n = min(Self.maxChunk, frames - offset)
            let l = left + offset
            if isStereo {
                let r = right.map { $0 + offset } ?? scratchRight
                generator.render(left: l, right: r, frames: n, params: p)
                for i in 0..<n {
                    currentGain += (target - currentGain) * coeff
                    l[i] *= currentGain
                    r[i] *= currentGain
                    sumSquares += (l[i] * l[i] + r[i] * r[i]) * 0.5
                }
            } else {
                generator.render(left: l, right: nil, frames: n, params: p)
                for i in 0..<n {
                    currentGain += (target - currentGain) * coeff
                    l[i] *= currentGain
                    sumSquares += l[i] * l[i]
                }
                // Duplicate mono into any extra channels the node format exposes.
                if let right { (right + offset).update(from: l, count: n) }
            }
            offset += n
        }
        state.publishLevel(frames > 0 ? (sumSquares / Float(frames)).squareRoot() : 0)
        return true
    }
}
