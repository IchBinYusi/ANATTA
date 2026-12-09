//
//  SpatialCoordinateTests.swift
//  AuraSonicTests
//
//  3D listener-space math behind HRTF positioning and the perspective mixer.
//

import Foundation
import Testing
@testable import AuraSonic

@Suite("SpatialCoordinate")
struct SpatialCoordinateTests {
    static func close(_ a: Float, _ b: Float, _ eps: Float = 1e-4) -> Bool { abs(a - b) <= eps }

    @Test("Cartesian follows AVAudioEnvironmentNode axes (+X right, +Y up, −Z ahead)")
    func cartesianAxes() {
        let r = SpatialCoordinate.stageRadiusMeters
        let ahead = SpatialCoordinate(azimuth: 0, distance: 1).cartesian
        #expect(Self.close(ahead.x, 0) && Self.close(ahead.y, 0) && Self.close(ahead.z, -r))

        let right = SpatialCoordinate(degrees: 90, distance: 1).cartesian
        #expect(Self.close(right.x, r) && Self.close(right.z, 0))

        let behind = SpatialCoordinate(degrees: 180, distance: 0.5).cartesian
        #expect(Self.close(behind.z, r * 0.5))

        let raised = SpatialCoordinate(azimuth: 0, elevation: 1, distance: 1).cartesian
        #expect(Self.close(raised.y, r * sinf(.pi / 3)))
        #expect(Self.close(raised.z, -r * cosf(.pi / 3)))
    }

    @Test("Cartesian length equals distance × stage radius")
    func cartesianLength() {
        for az in stride(from: Float(-180), through: 180, by: 30) {
            for el in [Float(-1), -0.4, 0, 0.7, 1] {
                let c = SpatialCoordinate(degrees: az, elevation: el, distance: 0.6)
                let p = c.cartesian
                let len = (p.x * p.x + p.y * p.y + p.z * p.z).squareRoot()
                #expect(Self.close(len, 0.6 * SpatialCoordinate.stageRadiusMeters, 1e-3))
            }
        }
    }

    @Test("Stage projection round-trips through init(stageX:stageY:)")
    func stageRoundTrip() {
        for az in stride(from: Float(-170), through: 170, by: 17) {
            for d in [Float(0.15), 0.3, 0.55, 0.8, 1.0] {
                let original = SpatialCoordinate(degrees: az, elevation: 0.25, distance: d)
                let restored = SpatialCoordinate(stageX: original.stageX, stageY: original.stageY, elevation: 0.25)
                #expect(Self.close(restored.distance, original.distance))
                #expect(Self.close(SpatialCoordinate.wrapAngle(restored.azimuth - original.azimuth), 0, 1e-3))
                #expect(restored.elevation == original.elevation)
            }
        }
        // Ahead is the top of the stage (negative Y in SwiftUI space).
        let ahead = SpatialCoordinate(stageX: 0, stageY: -0.5)
        #expect(Self.close(ahead.azimuth, 0))
        let right = SpatialCoordinate(stageX: 0.5, stageY: 0)
        #expect(Self.close(right.azimuthDegrees, 90, 1e-3))
    }

    @Test("Distance and elevation are clamped to their legal ranges")
    func bounds() {
        #expect(SpatialCoordinate(azimuth: 0, distance: 0).distance == SpatialCoordinate.minimumDistance)
        #expect(SpatialCoordinate(azimuth: 0, distance: 9).distance == SpatialCoordinate.maximumDistance)
        #expect(SpatialCoordinate(azimuth: 0, elevation: 4, distance: 0.5).elevation == 1)
        #expect(SpatialCoordinate(azimuth: 0, elevation: -4, distance: 0.5).elevation == -1)
        // Dragging beyond the horizon ring stays on it.
        #expect(SpatialCoordinate(stageX: 3, stageY: -4).distance == 1)
        #expect(SpatialCoordinate(stageX: 0, stageY: 0).distance == SpatialCoordinate.minimumDistance)
    }

    @Test("Perspective scale shrinks monotonically from front to back")
    func perspectiveMonotonic() {
        var previous = Float.infinity
        for az in stride(from: Float(0), through: 180, by: 10) {
            let scale = SpatialCoordinate(degrees: az, distance: 0.9).perspectiveScale
            #expect(scale <= previous + 1e-6)
            previous = scale
        }
        let front = SpatialCoordinate(degrees: 0, distance: 1).perspectiveScale
        let back = SpatialCoordinate(degrees: 180, distance: 1).perspectiveScale
        #expect(front > back)
        for el in [Float(-1), 0, 1] {
            for az in stride(from: Float(-180), through: 180, by: 45) {
                let s = SpatialCoordinate(degrees: az, elevation: el, distance: 1).perspectiveScale
                #expect((0.72...1.33).contains(s))
            }
        }
        // Raised nodes read slightly closer.
        #expect(SpatialCoordinate(degrees: 30, elevation: 1, distance: 0.5).perspectiveScale >
                SpatialCoordinate(degrees: 30, elevation: -1, distance: 0.5).perspectiveScale)
    }

    @Test("Stereo pan stays in −1…1 and maps left/right correctly")
    func stereoPan() {
        for az in stride(from: Float(-360), through: 360, by: 7.5) {
            let pan = SpatialCoordinate(degrees: az, distance: 0.5).stereoPan
            #expect((-1...1).contains(pan))
        }
        #expect(Self.close(SpatialCoordinate(degrees: 90, distance: 0.5).stereoPan, 1))
        #expect(Self.close(SpatialCoordinate(degrees: -90, distance: 0.5).stereoPan, -1))
        #expect(Self.close(SpatialCoordinate(degrees: 0, distance: 0.5).stereoPan, 0))
    }

    @Test("Angles wrap into −π…π and non-finite input is neutralized")
    func wrapping() {
        #expect(Self.close(abs(SpatialCoordinate.wrapAngle(3 * .pi)), .pi, 1e-4))
        #expect(Self.close(SpatialCoordinate.wrapAngle(2 * .pi + 0.25), 0.25, 1e-4))
        #expect(Self.close(SpatialCoordinate.wrapAngle(-2 * .pi - 0.25), -0.25, 1e-4))
        #expect(SpatialCoordinate.wrapAngle(.nan) == 0)
        #expect(SpatialCoordinate.wrapAngle(.infinity) == 0)
        #expect(Self.close(SpatialCoordinate(degrees: 450, distance: 0.5).azimuthDegrees, 90, 1e-3))
    }
}
