//
//  MotionAndModelsTests.swift
//  AuraSonicTests
//
//  Motion low-pass filtering, the authored preset catalog and Codable
//  backward compatibility of persisted layers.
//

import Foundation
import Testing
@testable import AuraSonic

@Suite("MotionLowPassFilter")
struct MotionLowPassFilterTests {
    @Test("First sample primes the filter directly")
    func priming() {
        var filter = MotionLowPassFilter(alpha: 0.2)
        #expect(!filter.isPrimed)
        let out = filter.filter(SIMD3(0.5, -0.25, 1))
        #expect(out == SIMD3(0.5, -0.25, 1))
        #expect(filter.isPrimed)
    }

    @Test("Subsequent samples move by alpha and converge")
    func smoothing() {
        var filter = MotionLowPassFilter(alpha: 0.25)
        filter.filter(.zero)
        let step = filter.filter(SIMD3(1, -1, 0.4))
        #expect(abs(step.x - 0.25) < 1e-6)
        #expect(abs(step.y + 0.25) < 1e-6)
        #expect(abs(step.z - 0.1) < 1e-6)
        for _ in 0..<80 { filter.filter(SIMD3(1, -1, 0.4)) }
        #expect(abs(filter.value.x - 1) < 1e-4)
        #expect(abs(filter.value.z - 0.4) < 1e-4)
    }

    @Test("Yaw follows the shortest arc across ±π")
    func yawWraparound() {
        var filter = MotionLowPassFilter(alpha: 0.5)
        filter.filter(SIMD3(0, 0, 3.1))
        let out = filter.filter(SIMD3(0, 0, -3.1))
        // Shortest path is +0.083 rad through π, never back through 0.
        #expect(abs(abs(out.z) - .pi) < 0.05, "yaw swung to \(out.z)")
        #expect((-Float.pi...Float.pi).contains(out.z))
    }

    @Test("Reset un-primes and alpha is clamped")
    func resetAndClamp() {
        var filter = MotionLowPassFilter(alpha: 3)
        #expect(filter.alpha == 1)
        filter.filter(SIMD3(1, 1, 1))
        filter.reset()
        #expect(!filter.isPrimed)
        #expect(filter.value == .zero)
        #expect(MotionLowPassFilter(alpha: -1).alpha == 0)
    }

    @Test("Angle normalization is bounded, odd and monotonic")
    func normalization() {
        let maxAngle = Float.pi / 6
        #expect(MotionLowPassFilter.normalize(angle: 0, maxAngle: maxAngle) == 0)
        #expect(MotionLowPassFilter.normalize(angle: 1, maxAngle: 0) == 0)
        #expect(MotionLowPassFilter.normalize(angle: .nan, maxAngle: maxAngle) == 0)
        #expect(abs(MotionLowPassFilter.normalize(angle: maxAngle, maxAngle: maxAngle) - 1) < 1e-5)
        var previous: Float = -2
        for a in stride(from: -Float.pi, through: Float.pi, by: 0.05) {
            let v = MotionLowPassFilter.normalize(angle: a, maxAngle: maxAngle)
            #expect((-1...1).contains(v))
            #expect(v >= previous - 1e-6)
            #expect(abs(v + MotionLowPassFilter.normalize(angle: -a, maxAngle: maxAngle)) < 1e-5)
            previous = v
        }
    }

    @Test("Relative angles wrap around the calibration reference")
    func relative() {
        #expect(abs(MotionLowPassFilter.relative(-3.0, reference: 3.0) - (2 * .pi - 6)) < 1e-4)
        #expect(abs(MotionLowPassFilter.relative(0.5, reference: 0.2) - 0.3) < 1e-6)
    }
}

@Suite("Soundscape catalog & models")
struct SoundscapeModelTests {
    @Test("Catalog contains six well-formed presets")
    func catalogIntegrity() {
        let catalog = SoundscapePreset.catalog
        #expect(catalog.count == 6)
        #expect(Set(catalog.map(\.id)).count == 6)
        #expect(Set(catalog.map(\.title)).count == 6)
        let allLayerIDs = catalog.flatMap { $0.layers.map(\.id) }
        #expect(Set(allLayerIDs).count == allLayerIDs.count, "layer ids must be unique across the catalog")

        for preset in catalog {
            #expect(!preset.isCustom)
            #expect(SoundscapePreset.preset(withID: preset.id) == preset)
            #expect(preset.layers.count == SynthLayerKind.allCases.count)
            #expect(Set(preset.layers.map(\.kind)) == Set(SynthLayerKind.allCases), "\(preset.id) needs one voice per kind")
            #expect((0...1).contains(preset.reverbWetMix))
            #expect(preset.baseFrequency > 20 && preset.baseFrequency < 400)
            #expect(preset.bpmPulse > 0)
            for layer in preset.layers {
                #expect((0...1).contains(layer.gain))
                #expect((0...1).contains(layer.tone))
                #expect((0...1).contains(layer.texture))
                #expect(layer.colorHex.hasPrefix("#") && layer.colorHex.count == 7)
                #expect((SpatialCoordinate.minimumDistance...SpatialCoordinate.maximumDistance).contains(layer.position.distance))
            }
        }
    }

    @Test("Catalog layer ids are stable across launches")
    func stableIDs() {
        #expect(SoundscapePreset.obsidianTide.layers[0].id.uuidString == "A5A50000-0000-4000-8000-000000000000")
        #expect(SoundscapePreset.solarCorona.layers[2].id.uuidString == "A5A50000-0000-4000-8000-000000000012")
    }

    @Test("replacingLayer swaps by id/kind and appends when absent")
    func replacingLayer() throws {
        let preset = SoundscapePreset.kyotoRain
        var drone = try #require(preset.layer(for: .subDrone))
        drone.gain = 0.11
        let edited = preset.replacingLayer(drone)
        #expect(edited.layers.count == preset.layers.count)
        #expect(edited.layer(for: .subDrone)?.gain == 0.11)

        var trimmed = preset
        trimmed.layers.removeAll { $0.kind == .crystalChimes }
        let chimes = try #require(preset.layer(for: .crystalChimes))
        #expect(trimmed.replacingLayer(chimes).layers.count == preset.layers.count)
    }

    @Test("SoundLayerConfig decodes legacy JSON without texture")
    func codableBackwardCompatibility() throws {
        let legacy = """
        {
          "id": "A5A50000-0000-4000-8000-0000000000AA",
          "kind": "atmosphere",
          "name": "Rainfall",
          "symbolName": "cloud.rain",
          "gain": 0.7,
          "tone": 0.4,
          "isMuted": false,
          "position": { "azimuth": 1.0, "elevation": 0.2, "distance": 0.6 },
          "colorHex": "#38BDF8"
        }
        """
        let layer = try JSONDecoder().decode(SoundLayerConfig.self, from: Data(legacy.utf8))
        #expect(layer.texture == 0.5)
        #expect(layer.kind == .atmosphere)
        #expect(layer.name == "Rainfall")
        #expect(abs(layer.gain - 0.7) < 1e-6)
        #expect(abs(layer.position.distance - 0.6) < 1e-6)
    }

    @Test("SoundLayerConfig fills every missing optional field with a default")
    func codableMinimal() throws {
        let layer = try JSONDecoder().decode(SoundLayerConfig.self, from: Data(#"{"kind":"binauralPulse"}"#.utf8))
        #expect(layer.name == SynthLayerKind.binauralPulse.displayName)
        #expect(layer.symbolName == SynthLayerKind.binauralPulse.defaultSymbolName)
        #expect(layer.gain == 0.5 && layer.tone == 0.5 && layer.texture == 0.5)
        #expect(!layer.isMuted)
        #expect(layer.position == .front)
    }

    @Test("Layers, palettes and presets round-trip through JSON")
    func codableRoundTrip() throws {
        for preset in SoundscapePreset.catalog {
            let data = try JSONEncoder().encode(preset)
            let decoded = try JSONDecoder().decode(SoundscapePreset.self, from: data)
            #expect(decoded == preset)
        }
    }

    @Test("Out-of-range values are clamped on construction")
    func clamping() {
        let layer = SoundLayerConfig(kind: .subDrone, gain: 3, tone: -1, texture: 9, position: .front, colorHex: "#FFFFFF")
        #expect(layer.gain == 1 && layer.tone == 0 && layer.texture == 1)
        var muted = layer
        muted.isMuted = true
        #expect(muted.effectiveGain == 0)
    }

    @Test("Hex colors parse, re-encode and linearize")
    func colorHelpers() {
        let c = SIMD3<Float>(hex: "#38E8FF")
        #expect(c.hexString == "#38E8FF")
        #expect(SIMD3<Float>(hex: "nonsense") == SIMD3(0.5, 0.5, 0.5))
        let lin = SIMD3<Float>(1, 0.5, 0).linearized
        #expect(abs(lin.x - 1) < 1e-5 && abs(lin.y - 0.21404) < 1e-3 && lin.z == 0)
    }

    @Test("Audio metrics energy blend stays normalized")
    func metricsEnergy() {
        #expect(AudioMetrics.silent.overallEnergy == 0)
        #expect(AudioMetrics.silent.spectrum.count == AudioMetrics.bandCount)
        let loud = AudioMetrics(bassEnergy: 1, midEnergy: 1, trebleEnergy: 1)
        #expect(abs(loud.overallEnergy - 1) < 1e-6)
        #expect(MotionVector(pitch: 0.2, roll: -0.4).tilt == SIMD2(-0.4, 0.2))
    }
}
