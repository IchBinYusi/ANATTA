//
//  SpectrumAnalyzerTests.swift
//  AuraSonicTests
//
//  vDSP FFT → 32 mel bands: peak placement, broad-band separation, silence
//  floor and input-length safety.
//

import Foundation
import Testing
@testable import AuraSonic

@Suite("SpectrumAnalyzer")
struct SpectrumAnalyzerTests {
    static let sampleRate: Double = 48_000

    static func sine(_ frequency: Double, amplitude: Float = 0.05, count: Int = 1024) -> [Float] {
        (0..<count).map { i in amplitude * Float(sin(2 * .pi * frequency * Double(i) / sampleRate)) }
    }

    static func argmax(_ values: [Float]) -> Int {
        values.indices.max { values[$0] < values[$1] } ?? 0
    }

    @Test("Sine peak lands in the band nearest its frequency", arguments: [80.0, 440.0, 1_000.0, 8_000.0])
    func peakBand(frequency: Double) {
        let analyzer = SpectrumAnalyzer()
        let metrics = analyzer.analyze(samples: Self.sine(frequency), sampleRate: Self.sampleRate, applySmoothing: false)
        #expect(metrics.spectrum.count == AudioMetrics.bandCount)

        let centers = analyzer.bandCenterFrequencies(sampleRate: Self.sampleRate)
        let peak = Self.argmax(metrics.spectrum)
        let octaveError = abs(log2(Double(centers[peak]) / frequency))
        // 1024-pt FFT @ 48 kHz has 46.9 Hz bins, so the lowest bands are bin-limited.
        let tolerance = frequency < 200 ? 0.75 : 0.25
        #expect(octaveError < tolerance, "peak band \(peak) centered at \(centers[peak]) Hz for a \(frequency) Hz tone")
        #expect(metrics.spectrum[peak] > 0.3)
    }

    @Test("Bass, mid and treble energies separate cleanly")
    func broadBandSeparation() {
        let analyzer = SpectrumAnalyzer()
        let low = analyzer.analyze(samples: Self.sine(80), sampleRate: Self.sampleRate, applySmoothing: false)
        #expect(low.bassEnergy > low.midEnergy)
        #expect(low.bassEnergy > low.trebleEnergy)

        let mid = analyzer.analyze(samples: Self.sine(1_000), sampleRate: Self.sampleRate, applySmoothing: false)
        #expect(mid.midEnergy > mid.bassEnergy)
        #expect(mid.midEnergy > mid.trebleEnergy)

        let high = analyzer.analyze(samples: Self.sine(8_000), sampleRate: Self.sampleRate, applySmoothing: false)
        #expect(high.trebleEnergy > high.bassEnergy)
        #expect(high.trebleEnergy > high.midEnergy)
    }

    @Test("Digital silence reports the −120 dB floor and an empty spectrum")
    func silenceFloor() {
        let analyzer = SpectrumAnalyzer()
        let metrics = analyzer.analyze(samples: [Float](repeating: 0, count: 1024), sampleRate: Self.sampleRate, applySmoothing: false)
        #expect(metrics.decibels == -120)
        #expect(metrics.rmsLevel == 0)
        #expect(metrics.peakLevel == 0)
        #expect(metrics.spectrum.allSatisfy { $0 == 0 })
        #expect(metrics.bassEnergy == 0 && metrics.midEnergy == 0 && metrics.trebleEnergy == 0)
    }

    @Test("RMS and dBFS match the analytic value of a sine")
    func levelMath() {
        let analyzer = SpectrumAnalyzer()
        let metrics = analyzer.analyze(samples: Self.sine(1_000, amplitude: 0.5), sampleRate: Self.sampleRate, applySmoothing: false)
        let expectedRMS: Float = 0.5 / 2.0.squareRoot().asFloat
        #expect(abs(metrics.rmsLevel - expectedRMS) < 0.01)
        #expect(abs(metrics.decibels - 20 * log10f(expectedRMS)) < 0.2)
        #expect(abs(metrics.peakLevel - 0.5) < 0.01)
    }

    @Test("Short, empty and oversized inputs are handled safely", arguments: [0, 1, 3, 100, 4_096])
    func inputLengthSafety(count: Int) {
        let analyzer = SpectrumAnalyzer()
        let metrics = analyzer.analyze(samples: Self.sine(440, count: count), sampleRate: Self.sampleRate)
        #expect(metrics.spectrum.count == AudioMetrics.bandCount)
        #expect(metrics.spectrum.allSatisfy { $0.isFinite && (0...1).contains($0) })
        #expect(metrics.decibels.isFinite && metrics.decibels >= -120)
    }

    @Test("Smoothing attacks quickly and releases slowly")
    func smoothingBallistics() {
        let analyzer = SpectrumAnalyzer()
        let tone = Self.sine(1_000)
        let first = analyzer.analyze(samples: tone, sampleRate: Self.sampleRate)
        let raw = analyzer.analyze(samples: tone, sampleRate: Self.sampleRate, applySmoothing: false)
        #expect(first.midEnergy > 0 && first.midEnergy < raw.midEnergy)

        let release = analyzer.analyze(samples: [Float](repeating: 0, count: 1024), sampleRate: Self.sampleRate)
        #expect(release.midEnergy > 0, "release should decay, not drop to zero instantly")
        analyzer.reset()
        let afterReset = analyzer.analyze(samples: [Float](repeating: 0, count: 1024), sampleRate: Self.sampleRate)
        #expect(afterReset.midEnergy == 0)
    }

    @Test("dB helpers clamp and normalize")
    func helpers() {
        #expect(SpectrumAnalyzer.decibels(fromAmplitude: 0) == -120)
        #expect(SpectrumAnalyzer.decibels(fromAmplitude: .nan) == -120)
        #expect(abs(SpectrumAnalyzer.decibels(fromAmplitude: 1)) < 1e-6)
        #expect(SpectrumAnalyzer.normalize(decibels: -72, floor: -72, ceiling: -6) == 0)
        #expect(SpectrumAnalyzer.normalize(decibels: 0, floor: -72, ceiling: -6) == 1)
        #expect(SpectrumAnalyzer.normalize(decibels: -39, floor: -72, ceiling: -6) == 0.5)
    }
}

private extension Double {
    var asFloat: Float { Float(self) }
}
