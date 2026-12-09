//
//  TelemetryInspectorSheet.swift
//  AuraSonic
//
//  Engineering showcase: live Metal GPU pipeline stats, the 32-band FFT and
//  audio graph state, CoreMotion attitude, and a CoreHaptics lab. Each panel
//  is its own view so only the panel whose data changed re-renders.
//

import SwiftUI

struct TelemetryInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AuraTheme.Spacing.md) {
                    MetalPipelinePanel()
                    AcousticEnginePanel()
                    MotionAttitudePanel()
                    HapticsLabPanel()
                }
                .padding(.horizontal, AuraTheme.Spacing.md)
                .padding(.bottom, AuraTheme.Spacing.xl)
            }
            .scrollIndicators(.hidden)
            .navigationTitle("Telemetry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

// MARK: - Shared panel chrome

private struct InspectorPanel<Content: View>: View {
    let title: String
    let symbolName: String
    var tint: Color = AuraTheme.Palette.luminousCyan
    var badge: StatusBadge?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AuraTheme.Spacing.md) {
            HStack(spacing: AuraTheme.Spacing.xs) {
                Image(systemName: symbolName)
                    .font(.headline)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer(minLength: AuraTheme.Spacing.xs)
                badge
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(AuraTheme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .spatialGlassCard(tint: tint, cornerRadius: AuraTheme.Radius.card, intensity: 0.55)
    }
}

private struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.16)))
    }
}

private struct MetricCell: View {
    let label: String
    let value: String
    var unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.auraMetric)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct KeyValueRow: View {
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))
            Spacer(minLength: AuraTheme.Spacing.sm)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Metal

private struct MetalPipelinePanel: View {
    @Environment(AppState.self) private var appState
    @State private var frameTimes: [Double] = []
    @State private var lastUpdate = Date.distantPast

    var body: some View {
        let t = appState.telemetry
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let stale = context.date.timeIntervalSince(lastUpdate) > 2
            InspectorPanel(
                title: "Metal GPU Pipeline",
                symbolName: "cpu",
                badge: badge(t, stale: stale)
            ) {
                HStack(spacing: AuraTheme.Spacing.md) {
                    MetricCell(label: "Frame rate", value: stale ? "—" : String(format: "%.0f", t.fps), unit: "fps")
                    MetricCell(label: "GPU frame time", value: stale || !t.isMetalActive ? "—" : String(format: "%.2f", t.gpuFrameTimeMs), unit: "ms")
                }
                FrameTimeSparkline(values: frameTimes)
                    .frame(height: 36)
                KeyValueRow(key: "Shader", value: t.isMetalActive ? "\(t.activeShaderName).metal" : t.activeShaderName)
                KeyValueRow(key: "Target", value: "120 Hz ProMotion · adaptive scale")
                if stale {
                    Text("The orb renderer pauses when Sanctuary is off-screen. Open Sanctuary to measure live frames.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .onAppear {
            if appState.selectedTab == .sanctuary && t.fps > 0 {
                lastUpdate = .now
                if frameTimes.isEmpty { frameTimes = [t.gpuFrameTimeMs] }
            }
        }
        .onChange(of: t) { _, newValue in
            lastUpdate = .now
            frameTimes.append(newValue.gpuFrameTimeMs)
            if frameTimes.count > 60 { frameTimes.removeFirst(frameTimes.count - 60) }
        }
    }

    private func badge(_ t: RenderTelemetry, stale: Bool) -> StatusBadge {
        if stale { return StatusBadge(text: "Idle", color: .gray) }
        return t.isMetalActive
            ? StatusBadge(text: "Metal Active", color: AuraTheme.Palette.signalGreen)
            : StatusBadge(text: "Fallback", color: AuraTheme.Palette.signalAmber)
    }
}

private struct FrameTimeSparkline: View {
    let values: [Double]

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else {
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: size.height - 1)); $0.addLine(to: CGPoint(x: size.width, y: size.height - 1)) },
                           with: .color(.white.opacity(0.15)), lineWidth: 1)
                return
            }
            // 8.33 ms = 120 Hz budget line.
            let ceiling = max(values.max() ?? 1, 8.33) * 1.15
            let budgetY = size.height * (1 - 8.33 / ceiling)
            ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: budgetY)); $0.addLine(to: CGPoint(x: size.width, y: budgetY)) },
                       with: .color(.white.opacity(0.2)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            var path = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: size.height * (1 - v / ceiling))
                i == 0 ? path.move(to: p) : path.addLine(to: p)
            }
            ctx.stroke(path, with: .color(AuraTheme.Palette.luminousCyan), lineWidth: 1.5)
        }
        .accessibilityLabel("GPU frame time history")
        .accessibilityValue(values.last.map { String(format: "%.2f milliseconds latest", $0) } ?? "No data")
    }
}

// MARK: - Acoustic engine

private struct AcousticEnginePanel: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let engine = appState.audioEngine
        let metrics = engine.metrics
        let palette = appState.selectedPreset.palette
        InspectorPanel(
            title: "32-Band FFT & Acoustic Engine",
            symbolName: "waveform",
            tint: palette.primaryColor,
            badge: modeBadge(engine.mode)
        ) {
            LiveSpectrumRibbon(showsReflection: false)
                .frame(height: 64)

            VStack(spacing: AuraTheme.Spacing.xs) {
                EnergyBar(label: "Bass", value: metrics.bassEnergy, color: palette.secondaryColor)
                EnergyBar(label: "Mid", value: metrics.midEnergy, color: palette.primaryColor)
                EnergyBar(label: "Treble", value: metrics.trebleEnergy, color: palette.accentColor)
            }

            HStack(spacing: AuraTheme.Spacing.md) {
                MetricCell(label: "RMS level", value: AuraFormat.decibels(metrics.decibels))
                MetricCell(label: "Sample rate", value: String(format: "%.1f", metrics.sampleRate / 1000), unit: "kHz")
            }

            KeyValueRow(key: "Output route", value: engine.routeName)
            KeyValueRow(key: "Spatializer", value: engine.isHeadphoneRoute ? "HRTF-HQ (headphones)" : "Auto (speaker)")
            KeyValueRow(key: "Reverb", value: AuraFormat.percent(Double(engine.reverbWetMix)))
            if let error = engine.lastErrorDescription {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(AuraTheme.Palette.signalAmber)
            }

            VStack(alignment: .leading, spacing: AuraTheme.Spacing.xs) {
                Text("Layer positions (meters)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                ForEach(appState.selectedPreset.layers) { layer in
                    LayerCoordinateRow(layer: layer)
                }
            }
            .padding(.top, AuraTheme.Spacing.xxs)
        }
    }

    private func modeBadge(_ mode: SpatialAudioEngine.PlaybackMode) -> StatusBadge {
        switch mode {
        case .spatialAudio: StatusBadge(text: "Spatial Audio", color: AuraTheme.Palette.signalGreen)
        case .syntheticPreview: StatusBadge(text: "Visual Preview", color: AuraTheme.Palette.signalAmber)
        case .stopped: StatusBadge(text: "Stopped", color: .gray)
        }
    }
}

private struct EnergyBar: View {
    let label: String
    let value: Float
    let color: Color

    var body: some View {
        HStack(spacing: AuraTheme.Spacing.sm) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 52, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * CGFloat(min(max(value, 0), 1)))
                        .shadow(color: color.opacity(0.6), radius: 4)
                }
            }
            .frame(height: 8)
            Text(AuraFormat.percent(Double(value)))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) energy")
        .accessibilityValue(AuraFormat.percent(Double(value)))
    }
}

private struct LayerCoordinateRow: View {
    let layer: SoundLayerConfig

    var body: some View {
        let p = layer.position.cartesian
        HStack(spacing: AuraTheme.Spacing.xs) {
            Circle().fill(layer.color).frame(width: 8, height: 8)
            Text(layer.name)
                .font(.footnote)
                .foregroundStyle(.white.opacity(layer.isMuted ? 0.45 : 0.85))
                .lineLimit(1)
            Spacer(minLength: AuraTheme.Spacing.xs)
            Text(layer.kind.isStereo
                 ? "stereo · pan \(AuraFormat.signed(layer.position.stereoPan))"
                 : "(\(AuraFormat.signed(p.x)), \(AuraFormat.signed(p.y)), \(AuraFormat.signed(p.z)))")
                .font(.auraMono)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.8))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layer.name)
        .accessibilityValue(layer.kind.isStereo
            ? "Stereo, bypasses HRTF"
            : String(format: "x %.2f, y %.2f, z %.2f meters", p.x, p.y, p.z))
    }
}

// MARK: - Motion

private struct MotionAttitudePanel: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let motion = appState.motionManager
        let v = motion.vector
        InspectorPanel(
            title: "CoreMotion Attitude",
            symbolName: "gyroscope",
            tint: AuraTheme.Palette.luminousCyan,
            badge: v.isHardwareActive
                ? StatusBadge(text: "Gyroscope", color: AuraTheme.Palette.signalGreen)
                : StatusBadge(text: motion.isHardwareAvailable ? "Paused" : "Simulated", color: AuraTheme.Palette.signalAmber)
        ) {
            HStack(alignment: .center, spacing: AuraTheme.Spacing.lg) {
                TiltReticle(tilt: v.tilt)
                    .frame(width: 112, height: 112)
                VStack(alignment: .leading, spacing: AuraTheme.Spacing.sm) {
                    MetricCell(label: "Pitch (normalized)", value: AuraFormat.signed(v.pitch))
                    MetricCell(label: "Roll (normalized)", value: AuraFormat.signed(v.roll))
                    MetricCell(label: "Yaw", value: AuraFormat.degrees(v.yaw * 180 / .pi))
                }
            }
            if !v.isHardwareActive {
                Text("No device-motion hardware here, so a gentle synthetic drift drives the light. Drag on the orb to steer it.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Button {
                motion.calibrate()
                appState.haptics.playPresetSnap()
            } label: {
                Label("Recalibrate", systemImage: "scope")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: AuraTheme.Metrics.minTouchTarget)
            }
            .buttonStyle(.bordered)
            .accessibilityHint("Treats the current device orientation as level.")
        }
    }
}

private struct TiltReticle: View {
    let tilt: SIMD2<Float>

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            for k in 1...3 {
                let rr = r * CGFloat(k) / 3
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                           with: .color(.white.opacity(k == 3 ? 0.3 : 0.12)), lineWidth: 1)
            }
            var cross = Path()
            cross.move(to: CGPoint(x: c.x - r, y: c.y)); cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
            cross.move(to: CGPoint(x: c.x, y: c.y - r)); cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
            ctx.stroke(cross, with: .color(.white.opacity(0.15)), lineWidth: 0.75)

            let dot = CGPoint(x: c.x + CGFloat(tilt.x) * r, y: c.y - CGFloat(tilt.y) * r)
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 6))
                glow.fill(Path(ellipseIn: CGRect(x: dot.x - 9, y: dot.y - 9, width: 18, height: 18)),
                          with: .color(AuraTheme.Palette.luminousCyan.opacity(0.8)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 5, y: dot.y - 5, width: 10, height: 10)), with: .color(.white))
        }
        .accessibilityElement()
        .accessibilityLabel("Tilt reticle")
        .accessibilityValue("Roll \(AuraFormat.signed(tilt.x)), pitch \(AuraFormat.signed(tilt.y))")
    }
}

// MARK: - Haptics lab

private struct HapticsLabPanel: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let haptics = appState.haptics
        InspectorPanel(
            title: "CoreHaptics Lab",
            symbolName: "hand.tap",
            tint: AuraTheme.Palette.luminousCyan,
            badge: haptics.supportsCoreHaptics
                ? StatusBadge(text: "Core Haptics", color: AuraTheme.Palette.signalGreen)
                : StatusBadge(text: "UIKit Fallback", color: AuraTheme.Palette.signalAmber)
        ) {
            Text(haptics.supportsCoreHaptics
                 ? "Feel each authored pattern exactly as the app plays it."
                 : "This device has no Taptic Engine for Core Haptics; patterns fall back to UIKit feedback (silent in Simulator).")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.65))
            HStack(spacing: AuraTheme.Spacing.xs) {
                HapticButton(title: "Orb Pulse", symbolName: "circle.circle") { haptics.playOrbPulse(intensity: 0.9) }
                HapticButton(title: "Preset Snap", symbolName: "rectangle.on.rectangle.angled") { haptics.playPresetSnap() }
                HapticButton(title: "Save Chime", symbolName: "checkmark.seal") { haptics.playSuccessChime() }
            }
        }
        .onAppear { haptics.prepare() }
    }
}

private struct HapticButton: View {
    let title: String
    let symbolName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: AuraTheme.Radius.chip, style: .continuous).fill(.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: AuraTheme.Radius.chip, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.75))
            .contentShape(RoundedRectangle(cornerRadius: AuraTheme.Radius.chip, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityHint("Plays the \(title) haptic pattern.")
    }
}

#Preview {
    Color.black
        .sheet(isPresented: .constant(true)) {
            TelemetryInspectorSheet()
        }
        .environment(AppState())
}
