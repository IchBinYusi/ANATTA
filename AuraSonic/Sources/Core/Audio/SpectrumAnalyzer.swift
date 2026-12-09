//
//  SpectrumAnalyzer.swift
//  AuraSonic
//
//  Accelerate/vDSP real FFT → 32 mel-spaced bands, bass/mid/treble energy,
//  RMS/peak and dBFS. Pure and deterministic: feed it samples, get metrics.
//
//  Thread safety: every mutable buffer is owned by the instance and guarded by
//  an `OSAllocatedUnfairLock`, so the analyzer can be shared across isolation
//  domains (`@unchecked Sendable`). Analysis never runs on the real-time render
//  thread — the engine feeds it from a tap / main-actor pump.
//

import Accelerate
import Foundation
import os

public final class SpectrumAnalyzer: @unchecked Sendable {

    public struct Configuration: Sendable, Equatable {
        public var fftSize: Int
        public var bandCount: Int
        public var minFrequency: Float
        public var maxFrequency: Float
        /// Band amplitude (dBFS) mapped to 0.
        public var floorDecibels: Float
        /// Band amplitude (dBFS) mapped to 1.
        public var ceilingDecibels: Float
        /// Smoothing coefficient when a band rises (0...1, 1 = instant).
        public var attack: Float
        /// Smoothing coefficient when a band falls (0...1, small = slow decay).
        public var release: Float
        public var bassRange: ClosedRange<Float>
        public var midRange: ClosedRange<Float>
        public var trebleRange: ClosedRange<Float>

        public init(
            fftSize: Int = 1024,
            bandCount: Int = AudioMetrics.bandCount,
            minFrequency: Float = 30,
            maxFrequency: Float = 16_000,
            floorDecibels: Float = -72,
            ceilingDecibels: Float = -6,
            attack: Float = 0.55,
            release: Float = 0.12,
            bassRange: ClosedRange<Float> = 20...250,
            midRange: ClosedRange<Float> = 250...4_000,
            trebleRange: ClosedRange<Float> = 4_000...16_000
        ) {
            self.fftSize = fftSize
            self.bandCount = bandCount
            self.minFrequency = minFrequency
            self.maxFrequency = maxFrequency
            self.floorDecibels = floorDecibels
            self.ceilingDecibels = ceilingDecibels
            self.attack = attack
            self.release = release
            self.bassRange = bassRange
            self.midRange = midRange
            self.trebleRange = trebleRange
        }

        public static let standard = Configuration()
    }

    public let configuration: Configuration
    public var fftSize: Int { configuration.fftSize }
    public var bandCount: Int { configuration.bandCount }

    private let lock = OSAllocatedUnfairLock()
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private let halfSize: Int

    // Work buffers (preallocated, guarded by `lock`).
    private var window: [Float]
    private var windowed: [Float]
    private var realPart: [Float]
    private var imagPart: [Float]
    private var power: [Float]
    private var rawBands: [Float]
    private var smoothedBands: [Float]
    private var smoothedBass: Float = 0
    private var smoothedMid: Float = 0
    private var smoothedTreble: Float = 0
    private var smoothedRMS: Float = 0
    private var smoothedPeak: Float = 0

    // Band → FFT bin mapping, rebuilt only when the sample rate changes.
    private var binLower: [Int]
    private var binUpper: [Int]
    private var mappedSampleRate: Double = 0

    public init(configuration: Configuration = .standard) {
        precondition(configuration.fftSize >= 64 && configuration.fftSize & (configuration.fftSize - 1) == 0,
                     "fftSize must be a power of two ≥ 64")
        precondition(configuration.bandCount > 0)
        self.configuration = configuration
        let n = configuration.fftSize
        self.log2n = vDSP_Length(log2(Double(n)).rounded())
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            fatalError("vDSP_create_fftsetup failed for n=\(n)")
        }
        self.fftSetup = setup
        self.halfSize = n / 2
        self.window = [Float](repeating: 0, count: n)
        self.windowed = [Float](repeating: 0, count: n)
        self.realPart = [Float](repeating: 0, count: n / 2)
        self.imagPart = [Float](repeating: 0, count: n / 2)
        self.power = [Float](repeating: 0, count: n / 2)
        self.rawBands = [Float](repeating: 0, count: configuration.bandCount)
        self.smoothedBands = [Float](repeating: 0, count: configuration.bandCount)
        self.binLower = [Int](repeating: 1, count: configuration.bandCount)
        self.binUpper = [Int](repeating: 1, count: configuration.bandCount)
        // Periodic Hann window: w[n] = 0.5 · (1 − cos(2πn/N)).
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_DENORM))
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    // MARK: - Public API

    /// Analyzes the most recent `fftSize` samples of `samples` (zero-padded on
    /// the left if fewer are supplied).
    ///
    /// - Parameter applySmoothing: When `false` the returned spectrum/energies
    ///   are the instantaneous values for this block (ideal for unit tests);
    ///   the internal smoothing state is still updated.
    public func analyze(samples: [Float], sampleRate: Double, applySmoothing: Bool = true) -> AudioMetrics {
        samples.withUnsafeBufferPointer { analyze($0, sampleRate: sampleRate, applySmoothing: applySmoothing) }
    }

    /// Pointer-based variant used by the engine (no intermediate array copy).
    public func analyze(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double, applySmoothing: Bool = true) -> AudioMetrics {
        lock.lock()
        defer { lock.unlock() }
        return performAnalysis(samples, sampleRate: max(sampleRate, 1), applySmoothing: applySmoothing)
    }

    /// Clears smoothing state (e.g. on preset switch or engine restart).
    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        for i in smoothedBands.indices { smoothedBands[i] = 0 }
        smoothedBass = 0
        smoothedMid = 0
        smoothedTreble = 0
        smoothedRMS = 0
        smoothedPeak = 0
    }

    /// Center frequency (Hz) of each band for axis labels.
    public func bandCenterFrequencies(sampleRate: Double) -> [Float] {
        let edges = Self.melBandEdges(count: bandCount, minFrequency: configuration.minFrequency,
                                      maxFrequency: min(configuration.maxFrequency, Float(sampleRate / 2) * 0.98))
        return (0..<bandCount).map { (edges[$0] * edges[$0 + 1]).squareRoot() }
    }

    // MARK: - Pure helpers

    /// Converts a linear amplitude to dBFS (floored at −120 dB).
    public static func decibels(fromAmplitude amplitude: Float) -> Float {
        guard amplitude > 0, amplitude.isFinite else { return -120 }
        return max(20 * log10f(amplitude), -120)
    }

    /// Maps dBFS into `0...1` between `floor` and `ceiling`.
    public static func normalize(decibels: Float, floor: Float, ceiling: Float) -> Float {
        guard ceiling > floor else { return 0 }
        return min(max((decibels - floor) / (ceiling - floor), 0), 1)
    }

    static func hzToMel(_ hz: Float) -> Float { 2595 * log10f(1 + hz / 700) }
    static func melToHz(_ mel: Float) -> Float { 700 * (powf(10, mel / 2595) - 1) }

    /// `count + 1` band edges evenly spaced on the mel scale.
    static func melBandEdges(count: Int, minFrequency: Float, maxFrequency: Float) -> [Float] {
        let lo = hzToMel(minFrequency)
        let hi = hzToMel(max(maxFrequency, minFrequency + 1))
        return (0...count).map { melToHz(lo + (hi - lo) * Float($0) / Float(count)) }
    }

    // MARK: - Core analysis (lock held)

    private func performAnalysis(_ input: UnsafeBufferPointer<Float>, sampleRate: Double, applySmoothing: Bool) -> AudioMetrics {
        let n = fftSize
        rebuildBinMapIfNeeded(sampleRate: sampleRate)

        // 1. Copy the latest n samples into `windowed`, zero-padding the front.
        let available = min(input.count, n)
        let padding = n - available
        windowed.withUnsafeMutableBufferPointer { dst in
            guard let base = dst.baseAddress else { return }
            if padding > 0 { base.update(repeating: 0, count: padding) }
            if available > 0, let src = input.baseAddress {
                (base + padding).update(from: src + (input.count - available), count: available)
            }
        }

        // 2. Time-domain level statistics on the un-windowed block.
        var rms: Float = 0
        var peak: Float = 0
        if available > 0 {
            windowed.withUnsafeBufferPointer { buf in
                let start = buf.baseAddress! + padding
                vDSP_rmsqv(start, 1, &rms, vDSP_Length(available))
                vDSP_maxmgv(start, 1, &peak, vDSP_Length(available))
            }
        }
        if !rms.isFinite { rms = 0 }
        if !peak.isFinite { peak = 0 }

        let isSilent = rms < 1e-7

        // 3. FFT → power spectrum (skipped entirely for digital silence).
        if isSilent {
            for i in rawBands.indices { rawBands[i] = 0 }
        } else {
            computePowerSpectrum()
        }

        // 4. Bands and broad energies, normalized through the dB window.
        let cfg = configuration
        let ampScale = 1 / Float(halfSize) // |X_zrip| = A·N/2 for a Hann-windowed sine of amplitude A.
        var bass: Float = 0, mid: Float = 0, treble: Float = 0
        if !isSilent {
            for band in 0..<bandCount {
                var sum: Float = 0
                for bin in binLower[band]...binUpper[band] { sum += power[bin] }
                let amplitude = sum.squareRoot() * ampScale
                rawBands[band] = Self.normalize(decibels: Self.decibels(fromAmplitude: amplitude),
                                                floor: cfg.floorDecibels, ceiling: cfg.ceilingDecibels)
            }
            bass = rangeEnergy(cfg.bassRange, sampleRate: sampleRate, ampScale: ampScale)
            mid = rangeEnergy(cfg.midRange, sampleRate: sampleRate, ampScale: ampScale)
            treble = rangeEnergy(cfg.trebleRange, sampleRate: sampleRate, ampScale: ampScale)
        }

        // 5. Asymmetric exponential smoothing (fast attack, buttery release).
        for i in 0..<bandCount {
            smoothedBands[i] = smooth(smoothedBands[i], toward: rawBands[i])
        }
        smoothedBass = smooth(smoothedBass, toward: bass)
        smoothedMid = smooth(smoothedMid, toward: mid)
        smoothedTreble = smooth(smoothedTreble, toward: treble)
        smoothedRMS = smooth(smoothedRMS, toward: rms)
        smoothedPeak = smooth(smoothedPeak, toward: peak)

        return AudioMetrics(
            spectrum: applySmoothing ? smoothedBands : rawBands,
            rmsLevel: applySmoothing ? smoothedRMS : rms,
            peakLevel: applySmoothing ? smoothedPeak : peak,
            bassEnergy: applySmoothing ? smoothedBass : bass,
            midEnergy: applySmoothing ? smoothedMid : mid,
            trebleEnergy: applySmoothing ? smoothedTreble : treble,
            layerLevels: [:],
            decibels: Self.decibels(fromAmplitude: rms),
            sampleRate: sampleRate
        )
    }

    @inline(__always)
    private func smooth(_ current: Float, toward target: Float) -> Float {
        let k = target > current ? configuration.attack : configuration.release
        let next = current + (target - current) * k
        return next < 1e-6 ? 0 : next
    }

    /// Windowed real FFT of `windowed` into `power` (|X|² per bin, DC..N/2−1).
    private func computePowerSpectrum() {
        let n = fftSize
        let half = halfSize
        windowed.withUnsafeMutableBufferPointer { samples in
            window.withUnsafeBufferPointer { hann in
                vDSP_vmul(samples.baseAddress!, 1, hann.baseAddress!, 1, samples.baseAddress!, 1, vDSP_Length(n))
            }
        }

        realPart.withUnsafeMutableBufferPointer { realBuf in
            imagPart.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                windowed.withUnsafeBufferPointer { timeBuf in
                    timeBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                // zrip packs the Nyquist term into imagp[0]; drop it so bin 0 is pure DC.
                imagBuf[0] = 0
                power.withUnsafeMutableBufferPointer { powerBuf in
                    vDSP_zvmags(&split, 1, powerBuf.baseAddress!, 1, vDSP_Length(half))
                }
            }
        }
        // Ignore DC entirely — it carries no musical information.
        power[0] = 0
    }

    private func rangeEnergy(_ range: ClosedRange<Float>, sampleRate: Double, ampScale: Float) -> Float {
        let binWidth = Float(sampleRate) / Float(fftSize)
        let lo = max(1, Int((range.lowerBound / binWidth).rounded(.up)))
        let hi = min(halfSize - 1, Int((range.upperBound / binWidth).rounded(.down)))
        guard hi >= lo else { return 0 }
        var sum: Float = 0
        for bin in lo...hi { sum += power[bin] }
        let amplitude = sum.squareRoot() * ampScale
        return Self.normalize(decibels: Self.decibels(fromAmplitude: amplitude),
                              floor: configuration.floorDecibels, ceiling: configuration.ceilingDecibels)
    }

    private func rebuildBinMapIfNeeded(sampleRate: Double) {
        guard sampleRate != mappedSampleRate else { return }
        mappedSampleRate = sampleRate
        let nyquist = Float(sampleRate / 2)
        let edges = Self.melBandEdges(count: bandCount, minFrequency: configuration.minFrequency,
                                      maxFrequency: min(configuration.maxFrequency, nyquist * 0.98))
        let binWidth = Float(sampleRate) / Float(fftSize)
        var previousUpper = 0
        for band in 0..<bandCount {
            var lo = Int((edges[band] / binWidth).rounded(.down))
            var hi = Int((edges[band + 1] / binWidth).rounded(.up)) - 1
            lo = min(max(lo, 1), halfSize - 1)
            hi = min(max(hi, lo), halfSize - 1)
            // Keep bands monotonic: never start before the previous band's start.
            if band > 0 { lo = max(lo, min(previousUpper, hi)) }
            binLower[band] = lo
            binUpper[band] = hi
            previousUpper = hi
        }
    }
}
