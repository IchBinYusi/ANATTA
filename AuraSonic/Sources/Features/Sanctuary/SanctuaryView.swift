//
//  SanctuaryView.swift
//  AuraSonic
//
//  The hero screen: nebula atmosphere, the raymarched Metal orb you can touch
//  (tap → ripple + resonance pulse, hold → resonance swell, drag → orbit the
//  key light when no gyro is present, flick → next world), a compact live HUD
//  and a glass control dock with spectrum, transport, timer and presets.
//

import SwiftUI
import simd

struct SanctuaryView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            NebulaBackgroundView(isActive: appState.selectedTab == .sanctuary)
                .ignoresSafeArea()

            VStack(spacing: AuraTheme.Spacing.sm) {
                SanctuaryHUD()
                    .padding(.horizontal, AuraTheme.Spacing.md)

                OrbStage(isActive: appState.selectedTab == .sanctuary && scenePhase == .active)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: AuraTheme.Spacing.sm) {
                    SanctuaryDock()
                        .padding(.horizontal, AuraTheme.Spacing.md)
                    PresetSwitcherStrip()
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .padding(.top, AuraTheme.Spacing.xs)
            .padding(.bottom, AuraTheme.Spacing.sm)
        }
    }
}

// MARK: - Orb stage

private struct OrbStage: View {
    var isActive: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var touch: TouchTracking?
    @State private var holdTask: Task<Void, Never>?

    private struct TouchTracking {
        var startedAt: Date
        var startLocation: CGPoint
        var hasMoved = false
        var isHolding = false
        var isOrbiting = false
    }

    private static let holdDelay: Duration = .milliseconds(320)
    private static let moveThreshold: CGFloat = 10

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let state = appState
            ZStack {
                AuraOrbView(
                    isActive: isActive,
                    provider: { state.makeOrbFrameInput() },
                    onTelemetry: { state.updateTelemetry($0) }
                )
                .frame(width: side, height: side)
                .gyroParallax(maxAngle: 0, depth: 10)

                // Transparent direct-manipulation surface.
                Color.clear
                    .contentShape(Circle().inset(by: side * 0.08))
                    .frame(width: side, height: side)
                    .gesture(orbGesture(side: side))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityElement()
        .accessibilityLabel("Aura orb")
        .accessibilityValue("\(appState.selectedPreset.title), \(appState.isPlaying ? "playing" : "paused")")
        .accessibilityHint("Double-tap to send a resonance pulse through the soundscape.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { appState.handleOrbTap(at: .zero) }
        .accessibilityAction(named: appState.isPlaying ? "Pause" : "Play") { appState.togglePlayback() }
        .accessibilityAction(named: "Next soundscape") { appState.selectAdjacentPreset(offset: 1) }
        .accessibilityAction(named: "Previous soundscape") { appState.selectAdjacentPreset(offset: -1) }
    }

    /// Converts a local point to normalized orb space (`-1...1`, y up).
    private func normalized(_ point: CGPoint, side: CGFloat) -> SIMD2<Float> {
        guard side > 0 else { return .zero }
        let x = Float(point.x / side) * 2 - 1
        let y = 1 - Float(point.y / side) * 2
        return simd_clamp(SIMD2(x, y), SIMD2(repeating: -1), SIMD2(repeating: 1))
    }

    private func orbGesture(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if touch == nil {
                    touch = TouchTracking(startedAt: .now, startLocation: value.startLocation)
                    scheduleHold(side: side)
                }
                guard var t = touch else { return }
                let distance = hypot(value.translation.width, value.translation.height)
                if distance > Self.moveThreshold { t.hasMoved = true }

                if t.isHolding {
                    // Ripple origin follows the finger; key light steers with it.
                    appState.updateOrbTouch(at: normalized(value.location, side: side))
                } else if t.hasMoved, !appState.motionManager.vector.isHardwareActive {
                    // No gyro (Simulator / unsupported): drag orbits the specular light.
                    t.isOrbiting = true
                    let roll = Float(value.translation.width / 140)
                    let pitch = Float(-value.translation.height / 140)
                    appState.motionManager.setManualTilt(pitch: pitch, roll: roll)
                }
                touch = t
            }
            .onEnded { value in
                holdTask?.cancel()
                holdTask = nil
                defer { touch = nil }
                guard let t = touch else { return }

                if t.isHolding {
                    appState.endOrbHold()
                    return
                }
                let elapsed = Date.now.timeIntervalSince(t.startedAt)
                let dx = value.predictedEndTranslation.width
                let isFlick = elapsed < 0.35 && abs(dx) > 140 && abs(dx) > abs(value.translation.height) * 1.6
                if t.isOrbiting { appState.motionManager.releaseManualTilt() }
                if isFlick {
                    appState.selectAdjacentPreset(offset: dx < 0 ? 1 : -1)
                } else if !t.hasMoved {
                    let p = normalized(value.location, side: side)
                    let centerBias = 1 - min(simd_length(p), 1)
                    appState.handleOrbTap(at: p, intensity: 0.6 + 0.4 * centerBias)
                }
            }
    }

    private func scheduleHold(side: CGFloat) {
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: Self.holdDelay)
            guard !Task.isCancelled, var t = touch, !t.hasMoved else { return }
            t.isHolding = true
            touch = t
            appState.beginOrbHold(at: normalized(t.startLocation, side: side))
        }
    }
}

// MARK: - Top HUD

private struct SanctuaryHUD: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let ink = AuraTheme.Ink(contrast: contrast)
        let engine = appState.audioEngine
        HStack(spacing: AuraTheme.Spacing.sm) {
            HStack(spacing: AuraTheme.Spacing.xs) {
                Image(systemName: routeSymbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(appState.selectedPreset.palette.accentColor)
                Text(routeLabel)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ink.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Output, \(routeLabel)")

            Capsule().fill(ink.hairline).frame(width: 1, height: 16)
                .accessibilityHidden(true)

            LiveDecibelReadout()
                .opacity(engine.isPlaying ? 1 : 0.5)

            if let text = appState.remainingTimerText {
                TimerPill(text: text, progress: appState.timerProgress, tint: appState.selectedPreset.palette.primaryColor)
                    .transition(.scale.combined(with: .opacity))
            }

            Spacer(minLength: 0)

            Button {
                appState.isInspectorPresented = true
            } label: {
                Image(systemName: "waveform.path.ecg")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ink.primary)
                    .frame(width: AuraTheme.Metrics.minTouchTarget, height: AuraTheme.Metrics.minTouchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Telemetry inspector")
            .accessibilityHint("Shows live Metal, audio, motion and haptics diagnostics.")
        }
        .padding(.leading, AuraTheme.Spacing.md)
        .padding(.trailing, AuraTheme.Spacing.xxs)
        .frame(minHeight: 52)
        .spatialGlassCard(tint: appState.selectedPreset.palette.primaryColor, cornerRadius: 26, intensity: 0.6)
        .animation(AuraTheme.Motion.snappy, value: appState.remainingTimerText == nil)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var routeLabel: String {
        let engine = appState.audioEngine
        if engine.mode == .syntheticPreview { return "Visual Preview" }
        return engine.isHeadphoneRoute ? "\(engine.routeName) · HRTF" : "Spatial Stereo"
    }

    private var routeSymbol: String {
        let engine = appState.audioEngine
        if engine.mode == .syntheticPreview { return "eye" }
        return engine.isHeadphoneRoute ? "headphones" : "hifispeaker.2.fill"
    }
}

/// Leaf view: re-renders at meter rate without invalidating the HUD.
private struct LiveDecibelReadout: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let db = appState.audioEngine.metrics.decibels
        Text(AuraFormat.decibels(db))
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("Level \(AuraFormat.decibels(db))")
    }
}

private struct TimerPill: View {
    var text: String
    var progress: Double
    var tint: Color

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
            Text(text)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(.white.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep timer, \(text) remaining")
    }
}

// MARK: - Bottom dock

private struct SanctuaryDock: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isSoundPanelPresented = false

    var body: some View {
        let ink = AuraTheme.Ink(contrast: contrast)
        let preset = appState.selectedPreset
        let palette = preset.palette

        VStack(spacing: AuraTheme.Spacing.md) {
            HStack(alignment: .top, spacing: AuraTheme.Spacing.sm) {
                VStack(alignment: .leading, spacing: AuraTheme.Spacing.xxs) {
                    Text(preset.title)
                        .font(.auraTitle)
                        .foregroundStyle(ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.opacity)
                    Text(preset.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(ink.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: AuraTheme.Spacing.xs) {
                    Text(preset.moodTag)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(palette.primaryColor.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(palette.primaryColor.opacity(0.35), lineWidth: 0.75))
                        .accessibilityLabel("Mood, \(preset.moodTag)")
                    if appState.hasUnsavedChanges {
                        Button {
                            appState.isMixSaveSheetPresented = true
                        } label: {
                            Label("Save Mix", systemImage: "square.and.arrow.down")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: AuraTheme.Metrics.minTouchTarget)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ink.primary)
                        .background(Capsule().fill(.white.opacity(0.1)))
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHint("Saves your edited layers as a custom mix.")
                    }
                }
            }

            LiveSpectrumRibbon()
                .frame(height: 56)

            HStack {
                SleepTimerMenu()
                Spacer()
                PlayPauseSphere()
                Spacer()
                Button {
                    isSoundPanelPresented = true
                } label: {
                    DockIcon(symbolName: "slider.horizontal.3", isActive: isSoundPanelPresented, tint: palette.primaryColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Volume and space")
                .accessibilityHint("Adjust master volume and reverb.")
                .popover(isPresented: $isSoundPanelPresented, arrowEdge: .bottom) {
                    SoundPanel()
                        .presentationCompactAdaptation(.popover)
                }
            }
        }
        .padding(AuraTheme.Spacing.lg)
        .spatialGlassCard(tint: palette.primaryColor, cornerRadius: AuraTheme.Radius.dock)
        .animation(AuraTheme.Motion.snappy, value: appState.hasUnsavedChanges)
    }
}

private struct DockIcon: View {
    var symbolName: String
    var isActive: Bool
    var tint: Color

    var body: some View {
        Image(systemName: symbolName)
            .font(.title3.weight(.semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isActive ? tint : .white)
            .frame(width: 52, height: 52)
            .background(Circle().fill(.white.opacity(isActive ? 0.14 : 0.07)))
            .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
            .contentShape(Circle())
    }
}

private struct SleepTimerMenu: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let selection = Binding<Int>(
            get: { appState.breathingTimerMinutes },
            set: { appState.startTimer(minutes: $0) }
        )
        Menu {
            Picker("Sleep Timer", selection: selection) {
                ForEach(AppState.timerOptions, id: \.self) { minutes in
                    Text(minutes == 0 ? "Off" : "\(minutes) minutes").tag(minutes)
                }
            }
        } label: {
            DockIcon(
                symbolName: appState.remainingTimerSeconds == nil ? "moon.zzz" : "moon.zzz.fill",
                isActive: appState.remainingTimerSeconds != nil,
                tint: appState.selectedPreset.palette.primaryColor
            )
        }
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(appState.remainingTimerText.map { "\($0) remaining" } ?? "Off")
    }
}

private struct PlayPauseSphere: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let palette = appState.selectedPreset.palette
        let playing = appState.isPlaying
        Button {
            appState.togglePlayback()
        } label: {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.accentColor, palette.primaryColor, palette.secondaryColor],
                            center: UnitPoint(x: 0.35, y: 0.28),
                            startRadius: 2,
                            endRadius: 56
                        )
                    )
                Ellipse()
                    .fill(LinearGradient(colors: [.white.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(width: 40, height: 20)
                    .offset(y: -20)
                    .blur(radius: 1)
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AuraTheme.Palette.obsidian)
                    .offset(x: playing ? 0 : 2)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: AuraTheme.Metrics.primaryControl, height: AuraTheme.Metrics.primaryControl)
            .shadow(color: palette.glowColor.opacity(playing ? 0.75 : 0.4), radius: playing ? 22 : 12)
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: playing)
        .accessibilityLabel(playing ? "Pause" : "Play")
        .accessibilityValue(appState.selectedPreset.title)
    }
}

/// Subtle physical press response for custom glass controls.
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(AuraTheme.Motion.snappy, value: configuration.isPressed)
    }
}

private struct SoundPanel: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let tint = appState.selectedPreset.palette.primaryColor
        VStack(alignment: .leading, spacing: AuraTheme.Spacing.md) {
            Text("Sound")
                .font(.headline)
            TactileSlider(
                "Master Volume",
                value: Binding(
                    get: { Double(appState.audioEngine.masterVolume) },
                    set: { appState.audioEngine.setMasterVolume(Float($0)) }
                ),
                tint: tint,
                symbolName: "speaker.wave.2.fill"
            )
            TactileSlider(
                "Space Reverb",
                value: Binding(
                    get: { Double(appState.selectedPreset.reverbWetMix) },
                    set: { appState.updateReverb(Float($0)) }
                ),
                tint: tint,
                symbolName: "dot.radiowaves.left.and.right"
            )
        }
        .padding(AuraTheme.Spacing.lg)
        .frame(width: 300)
    }
}

// MARK: - Preset switcher

private struct PresetSwitcherStrip: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrolledID: String?

    var body: some View {
        let selectedID = appState.selectedPreset.id
        let tiltDegrees = reduceMotion ? 0.0 : -24.0
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: AuraTheme.Spacing.xs) {
                ForEach(SoundscapePreset.catalog) { preset in
                    PresetChip(preset: preset, isSelected: preset.id == selectedID) {
                        appState.selectPreset(preset)
                    }
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .rotation3DEffect(
                                .degrees(phase.value * tiltDegrees),
                                axis: (x: 0, y: 1, z: 0),
                                perspective: 0.6
                            )
                            .scaleEffect(1 - abs(phase.value) * 0.08)
                            .opacity(1 - abs(phase.value) * 0.3)
                    }
                    .id(preset.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledID, anchor: .center)
        .contentMargins(.horizontal, AuraTheme.Spacing.md, for: .scrollContent)
        .frame(height: 52)
        .sensoryFeedback(.selection, trigger: scrolledID) { old, _ in old != nil }
        .onAppear { scrolledID = selectedID }
        .onChange(of: selectedID) { _, newID in
            guard SoundscapePreset.preset(withID: newID) != nil else { return }
            withAnimation(AuraTheme.Motion.adaptive(AuraTheme.Motion.smooth, reduceMotion: reduceMotion)) {
                scrolledID = newID
            }
        }
        .accessibilityLabel("Soundscapes")
    }
}

private struct PresetChip: View {
    var preset: SoundscapePreset
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        let palette = preset.palette
        Button(action: action) {
            HStack(spacing: AuraTheme.Spacing.xs) {
                PaletteOrb(palette: palette, size: 24, isGlowing: isSelected)
                Text(preset.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.78))
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .frame(minHeight: 48)
            .background(
                Capsule().fill(isSelected ? palette.primaryColor.opacity(0.24) : .white.opacity(0.06))
            )
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule().strokeBorder(isSelected ? palette.primaryColor.opacity(0.7) : .white.opacity(0.12), lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(preset.title)
        .accessibilityValue(isSelected ? "Selected" : preset.moodTag)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    SanctuaryView()
        .environment(AppState())
        .preferredColorScheme(.dark)
}
