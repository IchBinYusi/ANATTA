//
//  MotionManager.swift
//  AuraSonic
//
//  CoreMotion device attitude → calibrated, low-pass filtered, normalized tilt
//  that steers the orb's key light / refraction and the parallax of glass
//  surfaces. Falls back to an organic "breathing" drift (plus interactive drag
//  tilt) where device motion is unavailable, e.g. the Simulator.
//

import CoreMotion
import Foundation
import Observation
import QuartzCore

// MARK: - Pure filtering math (unit-testable)

/// Exponential low-pass filter over `(pitch, roll, yaw)`.
///
/// `y[n] = y[n-1] + α · (x[n] − y[n-1])`. Yaw is filtered on the shortest arc
/// so wrapping from `+π` to `−π` never produces a full-circle sweep.
public struct MotionLowPassFilter: Sendable, Equatable {
    public var alpha: Float
    public private(set) var value: SIMD3<Float>
    public private(set) var isPrimed: Bool

    public init(alpha: Float = 0.14, initial: SIMD3<Float> = .zero) {
        self.alpha = min(max(alpha, 0), 1)
        self.value = initial
        self.isPrimed = false
    }

    /// Filters a new `(pitch, roll, yaw)` sample. The first sample primes the
    /// filter directly (no slow ramp from zero on startup).
    @discardableResult
    public mutating func filter(_ input: SIMD3<Float>) -> SIMD3<Float> {
        guard isPrimed else {
            value = input
            isPrimed = true
            return value
        }
        let yawDelta = SpatialCoordinate.wrapAngle(input.z - value.z)
        value.x += alpha * (input.x - value.x)
        value.y += alpha * (input.y - value.y)
        value.z = SpatialCoordinate.wrapAngle(value.z + alpha * yawDelta)
        return value
    }

    public mutating func reset(to initial: SIMD3<Float> = .zero) {
        value = initial
        isPrimed = false
    }

    /// Maps an angle (radians) into `-1...1` given the angle that reaches full
    /// deflection, with a soft-knee so the edge is approached smoothly.
    public static func normalize(angle: Float, maxAngle: Float) -> Float {
        guard maxAngle > 0, angle.isFinite else { return 0 }
        let x = angle / maxAngle
        let shaped = tanhf(x * 1.15) / tanhf(1.15)
        return min(max(shaped, -1), 1)
    }

    /// Relative angle from a calibration reference, wrapped into `-π...π`.
    public static func relative(_ angle: Float, reference: Float) -> Float {
        SpatialCoordinate.wrapAngle(angle - reference)
    }
}

// MARK: - MotionManager

@Observable
@MainActor
public final class MotionManager {

    public private(set) var vector: MotionVector = .zero
    public private(set) var isRunning = false
    /// `true` when the device has a gyro-backed attitude source.
    public let isHardwareAvailable: Bool

    /// Tilt angle (radians) that produces full ±1 deflection.
    public var maxTiltAngle: Float = .pi / 6

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var filter = MotionLowPassFilter(alpha: 0.14)
    @ObservationIgnored private var reference = SIMD3<Float>(repeating: 0)
    @ObservationIgnored private var needsCalibration = true
    /// Normalized (pitch, roll) + yaw radians before manual blending.
    @ObservationIgnored private var baseTilt = SIMD3<Float>(repeating: 0)
    @ObservationIgnored private var fallbackTask: Task<Void, Never>?
    @ObservationIgnored private var manualTilt = SIMD2<Float>(0, 0)
    @ObservationIgnored private var manualWeight: Float = 0
    @ObservationIgnored private var isManualActive = false
    @ObservationIgnored private let startTime = CACurrentMediaTime()

    public init() {
        isHardwareAvailable = manager.isDeviceMotionAvailable
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
    }

    // MARK: Lifecycle

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        filter.reset()
        baseTilt = .zero
        needsCalibration = true

        if isHardwareAvailable {
            let referenceFrame: CMAttitudeReferenceFrame =
                CMMotionManager.availableAttitudeReferenceFrames().contains(.xArbitraryCorrectedZVertical)
                ? .xArbitraryCorrectedZVertical : .xArbitraryZVertical
            manager.startDeviceMotionUpdates(using: referenceFrame, to: .main) { [weak self] motion, _ in
                guard let attitude = motion?.attitude else { return }
                let sample = SIMD3<Float>(Float(attitude.pitch), Float(attitude.roll), Float(attitude.yaw))
                MainActor.assumeIsolated { self?.ingest(sample) }
            }
        }
        // The fallback loop also blends manual drag tilt on hardware devices.
        startFallbackLoop()
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
        fallbackTask?.cancel()
        fallbackTask = nil
        vector = MotionVector(isHardwareActive: false)
    }

    /// Treats the current physical attitude as neutral (0, 0).
    public func calibrate() {
        needsCalibration = true
        filter.reset()
    }

    /// Interactive tilt override (normalized `-1...1`), e.g. from a drag on
    /// the orb. Blends over hardware/fallback tilt; call `releaseManualTilt()`
    /// when the gesture ends to ease back.
    public func setManualTilt(pitch: Float, roll: Float) {
        manualTilt = SIMD2(min(max(roll, -1), 1), min(max(pitch, -1), 1))
        isManualActive = true
    }

    public func releaseManualTilt() {
        isManualActive = false
    }

    // MARK: Hardware path

    private func ingest(_ raw: SIMD3<Float>) {
        guard isRunning else { return }
        if needsCalibration {
            reference = raw
            needsCalibration = false
        }
        let relative = SIMD3<Float>(
            MotionLowPassFilter.relative(raw.x, reference: reference.x),
            MotionLowPassFilter.relative(raw.y, reference: reference.y),
            MotionLowPassFilter.relative(raw.z, reference: reference.z)
        )
        let filtered = filter.filter(relative)
        baseTilt = SIMD3(
            MotionLowPassFilter.normalize(angle: filtered.x, maxAngle: maxTiltAngle),
            MotionLowPassFilter.normalize(angle: filtered.y, maxAngle: maxTiltAngle),
            filtered.z
        )
        composeAndPublish()
    }

    // MARK: Fallback / manual blend loop

    private func startFallbackLoop() {
        fallbackTask?.cancel()
        fallbackTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick(now: CACurrentMediaTime())
                try? await Task.sleep(for: .nanoseconds(16_666_667))
            }
        }
    }

    private func tick(now: CFTimeInterval) {
        // Ease manual influence in (fast) and out (slow, organic settle).
        let target: Float = isManualActive ? 1 : 0
        let previousWeight = manualWeight
        manualWeight += (target - manualWeight) * (isManualActive ? 0.35 : 0.08)
        if manualWeight < 0.001 { manualWeight = 0 }

        if !isHardwareAvailable {
            // Organic breathing drift: two incommensurate slow sines per axis.
            let t = Float(now - startTime)
            let organic = SIMD3<Float>(
                0.22 * sinf(t * 0.37) + 0.08 * sinf(t * 0.91 + 1.3),
                0.24 * sinf(t * 0.29 + 0.7) + 0.07 * sinf(t * 1.13),
                0.15 * sinf(t * 0.11)
            )
            baseTilt = filter.filter(organic)
            composeAndPublish()
        } else if manualWeight > 0 || previousWeight > 0 {
            // Hardware publishes on its own cadence; re-compose only while a
            // manual drag is blending in or easing out.
            composeAndPublish()
        }
    }

    /// Single publisher: blends the base tilt (hardware or organic) with the
    /// manual drag tilt and writes `vector`.
    private func composeAndPublish() {
        let w = manualWeight
        let next = MotionVector(
            pitch: min(max(baseTilt.x * (1 - w) + manualTilt.y * w, -1), 1),
            roll: min(max(baseTilt.y * (1 - w) + manualTilt.x * w, -1), 1),
            yaw: SpatialCoordinate.wrapAngle(baseTilt.z),
            isHardwareActive: isHardwareAvailable && manager.isDeviceMotionActive
        )
        // Skip imperceptible changes to avoid needless observation churn.
        if abs(next.pitch - vector.pitch) > 0.0005 || abs(next.roll - vector.roll) > 0.0005
            || abs(next.yaw - vector.yaw) > 0.001 || next.isHardwareActive != vector.isHardwareActive {
            vector = next
        }
    }
}
