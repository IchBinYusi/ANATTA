//
//  OrbMetalView.swift
//  AuraSonic
//
//  Swift ⇄ Metal bridge for the raymarched orb:
//  • `OrbUniforms`      — byte-for-byte mirror of the MSL struct (128 bytes).
//  • `OrbFrameInput`    — Sendable per-frame snapshot pulled from app state.
//  • `OrbMetalRenderer` — MTKViewDelegate @ up to 120 Hz with FPS / GPU-time
//                         telemetry and adaptive resolution scaling.
//  • `OrbMetalView`     — UIViewRepresentable (transparent MTKView).
//  • `OrbFallbackView`  — MeshGradient orb when Metal is unavailable.
//  • `AuraOrbView`      — picks the right one; what Phase 2 screens embed.
//

import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import os

// MARK: - Uniforms (must match SpatialFluidOrb.metal)

/// Layout (bytes): resolution 0 · time 8 · bass 12 · mid 16 · treble 20 ·
/// rms 24 · _pad0 28 · tilt 32 · touchPoint 40 · touchRipple 48 ·
/// resonanceBoost 52 · reduceMotion 56 · _pad1 60 · primary 64 ·
/// secondary 80 · accent 96 · glow 112 → size/stride 128, alignment 16.
/// Swift lays out stored properties in declaration order with natural SIMD
/// alignment (SIMD2<Float> = 8, SIMD4<Float> = 16), identical to MSL.
public struct OrbUniforms: Sendable, Equatable {
    public var resolution: SIMD2<Float> = .zero
    public var time: Float = 0
    public var bass: Float = 0
    public var mid: Float = 0
    public var treble: Float = 0
    public var rms: Float = 0
    public var _pad0: Float = 0
    public var tilt: SIMD2<Float> = .zero
    public var touchPoint: SIMD2<Float> = .zero
    public var touchRipple: Float = 0
    public var resonanceBoost: Float = 0
    public var reduceMotion: Float = 0
    public var _pad1: Float = 0
    public var primaryColor: SIMD4<Float> = SIMD4(0.3, 0.5, 1, 1)
    public var secondaryColor: SIMD4<Float> = SIMD4(0.1, 0.1, 0.4, 1)
    public var accentColor: SIMD4<Float> = SIMD4(0.6, 0.85, 1, 1)
    public var glowColor: SIMD4<Float> = SIMD4(0.2, 0.35, 1, 1)

    public init() {}

    public static let expectedSize = 128

    /// Verifies the Swift layout against the MSL contract (debug assertion +
    /// unit-test hook).
    public static var isLayoutValid: Bool {
        MemoryLayout<OrbUniforms>.size == expectedSize
            && MemoryLayout<OrbUniforms>.stride == expectedSize
            && MemoryLayout<OrbUniforms>.offset(of: \.time) == 8
            && MemoryLayout<OrbUniforms>.offset(of: \.rms) == 24
            && MemoryLayout<OrbUniforms>.offset(of: \.tilt) == 32
            && MemoryLayout<OrbUniforms>.offset(of: \.touchPoint) == 40
            && MemoryLayout<OrbUniforms>.offset(of: \.touchRipple) == 48
            && MemoryLayout<OrbUniforms>.offset(of: \.reduceMotion) == 56
            && MemoryLayout<OrbUniforms>.offset(of: \.primaryColor) == 64
            && MemoryLayout<OrbUniforms>.offset(of: \.secondaryColor) == 80
            && MemoryLayout<OrbUniforms>.offset(of: \.accentColor) == 96
            && MemoryLayout<OrbUniforms>.offset(of: \.glowColor) == 112
    }
}

// MARK: - Frame input

/// Everything the orb needs for one frame. Pulled by the renderer on every
/// draw via a provider closure, so 120 Hz updates never invalidate SwiftUI.
public struct OrbFrameInput: Sendable, Equatable {
    public var bass: Float
    public var mid: Float
    public var treble: Float
    public var rms: Float
    /// (roll, pitch), `-1...1`.
    public var tilt: SIMD2<Float>
    /// Normalized `-1...1`, y up.
    public var touchPoint: SIMD2<Float>
    public var touchRipple: Float
    public var resonanceBoost: Float
    public var palette: SoundPalette

    public init(
        bass: Float = 0, mid: Float = 0, treble: Float = 0, rms: Float = 0,
        tilt: SIMD2<Float> = .zero, touchPoint: SIMD2<Float> = .zero,
        touchRipple: Float = 0, resonanceBoost: Float = 0,
        palette: SoundPalette = .obsidianVoid
    ) {
        self.bass = bass
        self.mid = mid
        self.treble = treble
        self.rms = rms
        self.tilt = tilt
        self.touchPoint = touchPoint
        self.touchRipple = touchRipple
        self.resonanceBoost = resonanceBoost
        self.palette = palette
    }

    public static let idle = OrbFrameInput()
}

public typealias OrbFrameProvider = @MainActor () -> OrbFrameInput
public typealias OrbTelemetryHandler = @MainActor (RenderTelemetry) -> Void

// MARK: - Capability probe

public enum OrbRenderSupport {
    public static let shaderName = "SpatialFluidOrb"
    public static let fallbackName = "MeshGradient Fallback"

    /// `true` when a Metal device exists and the orb shaders are in the
    /// default library (false in some previews / unsupported environments).
    public static let isMetalAvailable: Bool = {
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = device.makeDefaultLibrary() else { return false }
        return library.makeFunction(name: "orbVertexShader") != nil
            && library.makeFunction(name: "orbFragmentShader") != nil
    }()
}

// MARK: - Renderer

@MainActor
public final class OrbMetalRenderer: NSObject {

    public enum SetupError: Error {
        case noDevice, noLibrary, missingFunction, pipeline(any Error), noQueue
    }

    public var provider: OrbFrameProvider?
    public var onTelemetry: OrbTelemetryHandler?
    public var reduceMotion = false
    /// Upper bound for the drawable scale (perf/quality trade-off).
    public var maximumScale: CGFloat = 2.0
    public var minimumScale: CGFloat = 1.0

    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private var uniforms = OrbUniforms()
    private let startTime = CACurrentMediaTime()
    private var lastFrameTime = CACurrentMediaTime()

    // Smoothed, interpolated state (audio arrives ~60 Hz, frames up to 120 Hz).
    private var smoothed = OrbFrameInput.idle
    private var colorsPrimed = false

    // Telemetry.
    private var framesSinceReport = 0
    private var lastReportTime = CACurrentMediaTime()
    private var hostFrameAccumulator: Double = 0
    private let gpuTiming = OSAllocatedUnfairLock(initialState: GPUTimingWindow())

    // Adaptive resolution.
    private var currentScale: CGFloat = 2.0
    private var overBudgetTime: Double = 0
    private var underBudgetTime: Double = 0

    struct GPUTimingWindow: Sendable {
        var totalMs: Double = 0
        var samples: Int = 0
    }

    public init(view: MTKView, device: any MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw SetupError.noQueue }
        self.queue = queue
        guard let library = device.makeDefaultLibrary() else { throw SetupError.noLibrary }
        guard let vertex = library.makeFunction(name: "orbVertexShader"),
              let fragment = library.makeFunction(name: "orbFragmentShader") else { throw SetupError.missingFunction }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "SpatialFluidOrb"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        descriptor.colorAttachments[0].isBlendingEnabled = false // single pass writes every pixel (premultiplied)
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw SetupError.pipeline(error)
        }
        super.init()
        assert(OrbUniforms.isLayoutValid, "OrbUniforms layout drifted from SpatialFluidOrb.metal")
    }

    // MARK: Frame update

    private func updateUniforms(drawableSize: CGSize, now: CFTimeInterval) {
        let dt = Float(min(max(now - lastFrameTime, 1.0 / 240.0), 0.1))
        lastFrameTime = now
        let target = provider?() ?? .idle

        // Frame-rate independent smoothing.
        let kAudio = 1 - expf(-dt * 22)
        let kTilt = 1 - expf(-dt * 14)
        let kColor = 1 - expf(-dt * 2.6)
        smoothed.bass += (target.bass - smoothed.bass) * kAudio
        smoothed.mid += (target.mid - smoothed.mid) * kAudio
        smoothed.treble += (target.treble - smoothed.treble) * kAudio
        smoothed.rms += (target.rms - smoothed.rms) * kAudio
        smoothed.tilt += (target.tilt - smoothed.tilt) * kTilt
        smoothed.touchRipple = target.touchRipple // already an envelope
        smoothed.touchPoint = target.touchPoint
        smoothed.resonanceBoost += (target.resonanceBoost - smoothed.resonanceBoost) * kAudio

        // Locals (not an array) keep the 120 Hz path allocation-free.
        let palette = target.palette
        let primary = palette.linearRGBA(\.primary)
        let secondary = palette.linearRGBA(\.secondary)
        let accent = palette.linearRGBA(\.accent)
        let glow = palette.linearRGBA(\.glow)
        if !colorsPrimed {
            uniforms.primaryColor = primary
            uniforms.secondaryColor = secondary
            uniforms.accentColor = accent
            uniforms.glowColor = glow
            colorsPrimed = true
        } else {
            // Smooth palette crossfade between presets.
            uniforms.primaryColor += (primary - uniforms.primaryColor) * kColor
            uniforms.secondaryColor += (secondary - uniforms.secondaryColor) * kColor
            uniforms.accentColor += (accent - uniforms.accentColor) * kColor
            uniforms.glowColor += (glow - uniforms.glowColor) * kColor
        }

        uniforms.resolution = SIMD2(Float(drawableSize.width), Float(drawableSize.height))
        // Wrap time to preserve float precision over long sessions.
        uniforms.time = Float((now - startTime).truncatingRemainder(dividingBy: 3_600))
        uniforms.bass = smoothed.bass
        uniforms.mid = smoothed.mid
        uniforms.treble = smoothed.treble
        uniforms.rms = smoothed.rms
        uniforms.tilt = smoothed.tilt
        uniforms.touchPoint = smoothed.touchPoint
        uniforms.touchRipple = smoothed.touchRipple
        uniforms.resonanceBoost = smoothed.resonanceBoost
        uniforms.reduceMotion = reduceMotion ? 1 : 0

        hostFrameAccumulator += Double(dt)
    }

    // MARK: Telemetry & adaptive scale

    private func reportTelemetryIfNeeded(view: MTKView, now: CFTimeInterval) {
        framesSinceReport += 1
        let elapsed = now - lastReportTime
        guard elapsed >= 0.25 else { return }

        let fps = Double(framesSinceReport) / elapsed
        let window = gpuTiming.withLock { state -> GPUTimingWindow in
            let snapshot = state
            state = GPUTimingWindow()
            return snapshot
        }
        let gpuMs = window.samples > 0
            ? window.totalMs / Double(window.samples)
            : (hostFrameAccumulator / Double(max(framesSinceReport, 1))) * 1000
        framesSinceReport = 0
        hostFrameAccumulator = 0
        lastReportTime = now

        onTelemetry?(RenderTelemetry(fps: fps, gpuFrameTimeMs: gpuMs,
                                     activeShaderName: OrbRenderSupport.shaderName, isMetalActive: true))
        adaptResolution(view: view, gpuMs: gpuMs, hasGPUTiming: window.samples > 0, interval: elapsed)
    }

    private func adaptResolution(view: MTKView, gpuMs: Double, hasGPUTiming: Bool, interval: Double) {
        guard hasGPUTiming else { return }
        let budget = 1000.0 / Double(max(view.preferredFramesPerSecond, 30))
        if gpuMs > budget * 0.85 {
            overBudgetTime += interval
            underBudgetTime = 0
        } else if gpuMs < budget * 0.45 {
            underBudgetTime += interval
            overBudgetTime = 0
        } else {
            overBudgetTime = 0
            underBudgetTime = 0
        }

        var newScale = currentScale
        if overBudgetTime >= 1.0 {
            newScale = max(minimumScale, currentScale * 0.85)
            overBudgetTime = 0
        } else if underBudgetTime >= 3.0 {
            newScale = min(maximumScale, currentScale * 1.1)
            underBudgetTime = 0
        }
        if abs(newScale - currentScale) > 0.01 {
            currentScale = newScale
            view.contentScaleFactor = newScale
        }
    }

    func configureInitialScale(_ scale: CGFloat, view: MTKView) {
        currentScale = min(max(scale, minimumScale), maximumScale)
        view.contentScaleFactor = currentScale
    }
}

extension OrbMetalRenderer: MTKViewDelegate {
    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        uniforms.resolution = SIMD2(Float(size.width), Float(size.height))
    }

    public func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        guard let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = queue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        commandBuffer.label = "AuraOrbFrame"

        updateUniforms(drawableSize: view.drawableSize, now: now)

        encoder.label = "SpatialFluidOrb"
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<OrbUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        // Completion runs on a Metal-owned thread: nonisolated, lock-protected.
        let timing = gpuTiming
        commandBuffer.addCompletedHandler { @Sendable buffer in
            let start = buffer.gpuStartTime
            let end = buffer.gpuEndTime
            guard end > start, start > 0 else { return }
            let ms = (end - start) * 1000
            timing.withLock { state in
                state.totalMs += ms
                state.samples += 1
            }
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()

        reportTelemetryIfNeeded(view: view, now: now)
    }
}

// MARK: - UIViewRepresentable

public struct OrbMetalView: UIViewRepresentable {
    public var isActive: Bool
    public var provider: OrbFrameProvider
    public var onTelemetry: OrbTelemetryHandler?

    public init(isActive: Bool = true, provider: @escaping OrbFrameProvider, onTelemetry: OrbTelemetryHandler? = nil) {
        self.isActive = isActive
        self.provider = provider
        self.onTelemetry = onTelemetry
    }

    public final class Coordinator {
        var renderer: OrbMetalRenderer?
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIView(context: Context) -> MTKView {
        let device = MTLCreateSystemDefaultDevice()
        let view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.layer.isOpaque = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = 120 // needs CADisableMinimumFrameDurationOnPhone on iPhone
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = true
        view.isUserInteractionEnabled = false // gestures live in SwiftUI
        view.accessibilityElementsHidden = true

        if let device, let renderer = try? OrbMetalRenderer(view: view, device: device) {
            renderer.configureInitialScale(context.environment.displayScale, view: view)
            view.delegate = renderer
            context.coordinator.renderer = renderer
        } else {
            view.isPaused = true
        }
        apply(to: view, context: context)
        return view
    }

    public func updateUIView(_ view: MTKView, context: Context) {
        apply(to: view, context: context)
    }

    public static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
        coordinator.renderer = nil
    }

    private func apply(to view: MTKView, context: Context) {
        guard let renderer = context.coordinator.renderer else { return }
        renderer.provider = provider
        renderer.onTelemetry = onTelemetry
        renderer.reduceMotion = context.environment.accessibilityReduceMotion
        view.isPaused = !isActive
    }
}

// MARK: - Fallback (no Metal)

/// MeshGradient + layered radial glows approximating the orb when Metal is
/// unavailable (some SwiftUI previews / restricted environments).
public struct OrbFallbackView: View {
    public var provider: OrbFrameProvider
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(provider: @escaping OrbFrameProvider) {
        self.provider = provider
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { timeline in
            let input = provider()
            let t = Float(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3_600))
            let speed: Float = reduceMotion ? 0.25 : 1
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)
                let orbSize = side * 0.58 * CGFloat(1 + input.bass * 0.08 * speed + input.resonanceBoost * 0.06)
                let tiltOffset = CGSize(width: CGFloat(input.tilt.x) * side * 0.03, height: CGFloat(-input.tilt.y) * side * 0.03)
                let palette = input.palette

                ZStack {
                    // Outer corona.
                    Circle()
                        .fill(RadialGradient(colors: [palette.glowColor.opacity(0.55), .clear],
                                             center: .center, startRadius: orbSize * 0.3, endRadius: orbSize * 0.95))
                        .frame(width: orbSize * 1.9, height: orbSize * 1.9)
                        .opacity(Double(0.45 + input.rms * 0.9))
                        .blendMode(.plusLighter)

                    // Fluid body.
                    MeshGradient(
                        width: 3, height: 3,
                        points: Self.meshPoints(time: t * speed, bass: input.bass, mid: input.mid),
                        colors: [
                            palette.secondaryColor, palette.primaryColor, palette.secondaryColor,
                            palette.accentColor, palette.glowColor, palette.primaryColor,
                            palette.secondaryColor, palette.accentColor, palette.secondaryColor,
                        ],
                        smoothsColors: true
                    )
                    .frame(width: orbSize, height: orbSize)
                    .clipShape(Circle())
                    .overlay {
                        // Fresnel rim.
                        Circle()
                            .strokeBorder(
                                AngularGradient(colors: [palette.accentColor, palette.glowColor, palette.primaryColor, palette.accentColor],
                                                center: .center, angle: .radians(Double(t * 0.2 * speed))),
                                lineWidth: orbSize * 0.025
                            )
                            .blur(radius: orbSize * 0.012)
                            .blendMode(.plusLighter)
                    }
                    .overlay(alignment: .topLeading) {
                        // Tilt-steered specular highlight.
                        Ellipse()
                            .fill(RadialGradient(colors: [.white.opacity(0.75), .clear], center: .center, startRadius: 0, endRadius: orbSize * 0.12))
                            .frame(width: orbSize * 0.28, height: orbSize * 0.18)
                            .offset(x: orbSize * (0.24 + CGFloat(input.tilt.x) * 0.1), y: orbSize * (0.18 - CGFloat(input.tilt.y) * 0.1))
                            .blendMode(.plusLighter)
                    }
                    .scaleEffect(1 + CGFloat(input.touchRipple) * 0.04)

                    // Inner core luminescence.
                    Circle()
                        .fill(RadialGradient(colors: [palette.accentColor.opacity(0.8), .clear],
                                             center: .center, startRadius: 0, endRadius: orbSize * 0.3))
                        .frame(width: orbSize * 0.6, height: orbSize * 0.6)
                        .opacity(Double(0.35 + input.rms * 1.2 + input.resonanceBoost * 0.5))
                        .blendMode(.plusLighter)
                }
                .offset(tiltOffset)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .accessibilityHidden(true)
    }

    /// 3×3 mesh with an animated interior and edge points sliding along edges.
    static func meshPoints(time t: Float, bass: Float, mid: Float) -> [SIMD2<Float>] {
        let wobble = 0.08 + bass * 0.1
        let swirl = 0.05 + mid * 0.06
        return [
            SIMD2(0, 0), SIMD2(0.5 + swirl * sinf(t * 0.7), 0), SIMD2(1, 0),
            SIMD2(0, 0.5 + swirl * cosf(t * 0.6)),
            SIMD2(0.5 + wobble * sinf(t * 0.9), 0.5 + wobble * cosf(t * 1.1)),
            SIMD2(1, 0.5 + swirl * sinf(t * 0.8 + 1)),
            SIMD2(0, 1), SIMD2(0.5 + swirl * cosf(t * 0.5 + 2), 1), SIMD2(1, 1),
        ]
    }
}

// MARK: - Unified orb view

/// The orb to embed in screens: Metal when available, MeshGradient otherwise.
public struct AuraOrbView: View {
    public var isActive: Bool
    public var provider: OrbFrameProvider
    public var onTelemetry: OrbTelemetryHandler?

    public init(isActive: Bool = true, provider: @escaping OrbFrameProvider, onTelemetry: OrbTelemetryHandler? = nil) {
        self.isActive = isActive
        self.provider = provider
        self.onTelemetry = onTelemetry
    }

    public var body: some View {
        if OrbRenderSupport.isMetalAvailable {
            OrbMetalView(isActive: isActive, provider: provider, onTelemetry: onTelemetry)
        } else {
            OrbFallbackView(provider: provider)
                .onAppear {
                    onTelemetry?(RenderTelemetry(fps: 60, gpuFrameTimeMs: 0,
                                                 activeShaderName: OrbRenderSupport.fallbackName, isMetalActive: false))
                }
        }
    }
}
