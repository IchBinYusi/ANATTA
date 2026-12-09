//
//  SpatialGlassModifier.swift
//  AuraSonic
//
//  • `.spatialGlassCard(...)` — system material + obsidian tint + a separate
//    rim layer lit by the gyro-reactive `specularGlassRim` Metal shader. The
//    shader is applied to the rim layer only (never to the material itself),
//    because layer effects rasterize their content and would flatten the
//    live backdrop blur.
//  • `.gyroParallax(...)`   — physical 3D tilt + depth offset from device
//    attitude, disabled under Reduce Motion.
//
//  Both read the live device tilt from the `AppState` in the environment when
//  no explicit tilt is supplied, so only the modifier (not the parent view)
//  re-evaluates at sensor rate.
//

import SwiftUI

// MARK: - Glass card

public struct SpatialGlassCardModifier: ViewModifier {
    public var tint: Color
    public var tilt: SIMD2<Float>?
    public var cornerRadius: CGFloat
    public var intensity: Float

    @Environment(AppState.self) private var appState: AppState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let liveTilt = tilt ?? appState?.motionManager.vector.tilt ?? .zero
        let resolvedTilt = reduceMotion ? SIMD2<Float>(0, 0) : liveTilt

        content
            .background {
                ZStack {
                    if reduceTransparency {
                        shape.fill(AuraTheme.Palette.obsidianRaised)
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(AuraTheme.Palette.obsidian.opacity(0.42))
                    }
                    shape.fill(
                        RadialGradient(
                            colors: [tint.opacity(0.16), .clear],
                            center: .topLeading,
                            startRadius: 0,
                            endRadius: 420
                        )
                    )
                }
            }
            .overlay {
                GlassRimLayer(
                    tint: tint,
                    tilt: resolvedTilt,
                    cornerRadius: cornerRadius,
                    intensity: intensity,
                    animated: !reduceMotion,
                    contrast: contrast
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 14)
    }
}

/// The specular edge drawn on top of a glass surface.
struct GlassRimLayer: View {
    var tint: Color
    var tilt: SIMD2<Float>
    var cornerRadius: CGFloat
    var intensity: Float
    var animated: Bool
    var contrast: ColorSchemeContrast

    @State private var epoch = Date.now

    var body: some View {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        if animated && !lowPower {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                rim(time: Float(context.date.timeIntervalSince(epoch).truncatingRemainder(dividingBy: 3_600)))
            }
        } else {
            rim(time: 4.2)
        }
    }

    private func rim(time: Float) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let tilt = self.tilt
        let tint = self.tint
        let intensity = self.intensity
        return ZStack {
            shape.fill(Color.white.opacity(0.03))
            shape.strokeBorder(AuraTheme.glassStroke(tint: tint, contrast: contrast), lineWidth: 1.2)
        }
        .visualEffect { content, proxy in
            content.layerEffect(
                ShaderLibrary.specularGlassRim(
                    .float2(proxy.size),
                    .float2(Double(tilt.x), Double(tilt.y)),
                    .float(Double(time)),
                    .color(tint),
                    .float(Double(intensity))
                ),
                maxSampleOffset: CGSize(width: 4, height: 4)
            )
        }
    }
}

// MARK: - Gyro parallax

public struct GyroParallaxModifier: ViewModifier {
    public var tilt: SIMD2<Float>?
    public var maxAngle: Double
    public var depth: CGFloat
    public var reduceMotion: Bool?

    @Environment(AppState.self) private var appState: AppState?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    public func body(content: Content) -> some View {
        let disabled = reduceMotion ?? systemReduceMotion
        let t = disabled ? SIMD2<Float>(0, 0) : (tilt ?? appState?.motionManager.vector.tilt ?? .zero)
        let roll = Double(t.x)
        let pitch = Double(t.y)
        content
            .rotation3DEffect(.degrees(pitch * maxAngle), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .rotation3DEffect(.degrees(roll * maxAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            .offset(x: CGFloat(roll) * depth, y: CGFloat(-pitch) * depth)
    }
}

// MARK: - View API

public extension View {
    /// Frosted spatial glass surface with a gyro-lit specular rim.
    ///
    /// - Parameters:
    ///   - tint: Edge sheen and inner glow color (usually the preset palette).
    ///   - tilt: Explicit `(roll, pitch)`; `nil` reads live device attitude.
    ///   - cornerRadius: Continuous corner radius.
    ///   - intensity: Rim shader strength, `0...1`.
    func spatialGlassCard(
        tint: Color = AuraTheme.Palette.luminousCyan,
        tilt: SIMD2<Float>? = nil,
        cornerRadius: CGFloat = AuraTheme.Radius.card,
        intensity: Float = 0.75
    ) -> some View {
        modifier(SpatialGlassCardModifier(tint: tint, tilt: tilt, cornerRadius: cornerRadius, intensity: intensity))
    }

    /// Physical 3D parallax driven by device tilt.
    ///
    /// - Parameters:
    ///   - tilt: Explicit `(roll, pitch)`; `nil` reads live device attitude.
    ///   - maxAngle: Rotation in degrees at full deflection.
    ///   - depth: Translation in points at full deflection.
    ///   - reduceMotion: Override; `nil` follows the system setting.
    func gyroParallax(
        tilt: SIMD2<Float>? = nil,
        maxAngle: Double = 6,
        depth: CGFloat = 6,
        reduceMotion: Bool? = nil
    ) -> some View {
        modifier(GyroParallaxModifier(tilt: tilt, maxAngle: maxAngle, depth: depth, reduceMotion: reduceMotion))
    }
}
