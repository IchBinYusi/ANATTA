//
//  NebulaBackgroundView.swift
//  AuraSonic
//
//  Full-screen atmospheric backdrop rendered by the `nebulaAtmosphere`
//  stitchable shader, tinted by the active soundscape palette and breathing
//  with the live RMS level and device tilt. Worlds crossfade on preset change.
//  Reduce Motion (or Low Power Mode) swaps in a still, shader-free gradient.
//

import SwiftUI

public struct NebulaBackgroundView: View {
    /// Explicit palette; `nil` follows `appState.selectedPreset.palette`.
    public var palette: SoundPalette?
    /// Multiplier for the audio reactivity (`0` = static energy).
    public var reactivity: Float
    /// `false` freezes the shader timeline (e.g. while the hosting tab is hidden).
    public var isActive: Bool

    @Environment(AppState.self) private var appState: AppState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(palette: SoundPalette? = nil, reactivity: Float = 1, isActive: Bool = true) {
        self.palette = palette
        self.reactivity = reactivity
        self.isActive = isActive
    }

    public var body: some View {
        let resolved = palette ?? appState?.selectedPreset.palette ?? .obsidianVoid
        let still = reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
        ZStack {
            Group {
                if still {
                    NebulaStillGradient(palette: resolved)
                } else {
                    NebulaShaderLayer(palette: resolved, reactivity: reactivity, isActive: isActive)
                }
            }
            .id(resolved)
            .transition(.opacity)
        }
        .animation(AuraTheme.Motion.paletteGlide, value: resolved)
        .background(AuraTheme.Palette.obsidian)
        .accessibilityHidden(true)
    }
}

/// Live shader layer. Reads audio/motion inside the timeline so only this leaf
/// view redraws at frame rate.
private struct NebulaShaderLayer: View {
    let palette: SoundPalette
    let reactivity: Float
    let isActive: Bool

    @Environment(AppState.self) private var appState: AppState?
    @Environment(\.scenePhase) private var scenePhase
    @State private var epoch = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isActive || scenePhase != .active)) { context in
            let time = context.date.timeIntervalSince(epoch).truncatingRemainder(dividingBy: 7_200)
            let rms = appState?.audioEngine.metrics.rmsLevel ?? 0
            let energy = min(max(rms * 3.2 * reactivity, 0), 1)
            let tilt = appState?.motionManager.vector.tilt ?? .zero
            Rectangle()
                .fill(Color.black)
                .visualEffect { content, proxy in
                    content.colorEffect(
                        ShaderLibrary.nebulaAtmosphere(
                            .float2(proxy.size),
                            .float(time),
                            .float(Double(energy)),
                            .float2(Double(tilt.x), Double(tilt.y)),
                            .color(palette.primaryColor),
                            .color(palette.secondaryColor),
                            .color(palette.backgroundTopColor),
                            .color(palette.backgroundBottomColor)
                        )
                    )
                }
        }
    }
}

/// Shader-free fallback: obsidian gradient with a soft, static palette glow.
private struct NebulaStillGradient: View {
    let palette: SoundPalette

    var body: some View {
        ZStack {
            palette.backgroundGradient
            RadialGradient(
                colors: [palette.primaryColor.opacity(0.22), palette.secondaryColor.opacity(0.08), .clear],
                center: UnitPoint(x: 0.5, y: 0.36),
                startRadius: 10,
                endRadius: 460
            )
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
        }
    }
}
