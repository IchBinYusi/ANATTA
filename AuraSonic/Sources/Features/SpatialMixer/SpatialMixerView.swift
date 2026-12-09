//
//  SpatialMixerView.swift
//  AuraSonic
//
//  3D stage on top, Layer Sculptor below. The stage lives outside the scroll
//  view so dragging nodes never fights vertical scrolling.
//

import SwiftUI

struct SpatialMixerView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedLayerID: SoundLayerConfig.ID?

    var body: some View {
        let preset = appState.selectedPreset
        NavigationStack {
            VStack(spacing: 0) {
                SpatialStageView(selectedLayerID: $selectedLayerID)
                    .frame(minHeight: 250, idealHeight: 340, maxHeight: 380)
                    .padding(.horizontal, AuraTheme.Spacing.xs)

                ScrollView {
                    LayerSculptorPanel(selectedLayerID: $selectedLayerID)
                        .padding(.horizontal, AuraTheme.Spacing.md)
                        .padding(.top, AuraTheme.Spacing.xs)
                        .padding(.bottom, AuraTheme.Spacing.xl)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
            .background {
                NebulaBackgroundView(reactivity: 0.5, isActive: appState.selectedTab == .mixer)
                    .ignoresSafeArea()
            }
            .navigationTitle("Spatial Mixer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if appState.hasUnsavedChanges && !preset.isCustom {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Reset", systemImage: "arrow.counterclockwise") {
                            withAnimation(AuraTheme.Motion.smooth) { appState.resetCurrentPreset() }
                        }
                        .accessibilityHint("Restores the original \(preset.title) mix.")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.isMixSaveSheetPresented = true
                    } label: {
                        Label("Save Mix", systemImage: "square.and.arrow.down")
                            .labelStyle(.titleAndIcon)
                    }
                    .accessibilityHint("Name and save this arrangement to your library.")
                }
            }
        }
        .onAppear(perform: ensureSelection)
        .onChange(of: preset.id) { _, _ in ensureSelection() }
    }

    private func ensureSelection() {
        let layers = appState.selectedPreset.layers
        if selectedLayerID == nil || !layers.contains(where: { $0.id == selectedLayerID }) {
            selectedLayerID = layers.first?.id
        }
    }
}

// MARK: - Layer Sculptor

private struct LayerSculptorPanel: View {
    @Binding var selectedLayerID: SoundLayerConfig.ID?

    @Environment(AppState.self) private var appState
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let ink = AuraTheme.Ink(contrast: contrast)
        let preset = appState.selectedPreset
        let layer = preset.layers.first { $0.id == selectedLayerID }

        VStack(alignment: .leading, spacing: AuraTheme.Spacing.md) {
            LayerSelectorStrip(selectedLayerID: $selectedLayerID)

            if let layer {
                VStack(alignment: .leading, spacing: AuraTheme.Spacing.xs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(layer.name)
                            .font(.auraHeadline)
                            .foregroundStyle(ink.primary)
                        Spacer()
                        Text(positionCaption(layer.position))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(ink.secondary)
                            .accessibilityLabel(SpatialStageView.accessibilityValue(for: layer))
                    }

                    TactileSlider("Gain", value: binding(\.gain), tint: layer.color, symbolName: "speaker.wave.2.fill")
                    TactileSlider("Tone", value: binding(\.tone), tint: layer.color, symbolName: "slider.horizontal.below.rectangle",
                                  format: { "Filter \(AuraFormat.percent($0))" })
                    TactileSlider(layer.kind.textureLabel, value: binding(\.texture), tint: layer.color,
                                  symbolName: "circle.hexagonpath", format: Self.textureFormatter(for: layer.kind))
                    TactileSlider(
                        "Elevation",
                        value: elevationBinding(for: layer),
                        tint: layer.color,
                        symbolName: "arrow.up.and.down",
                        isEnabled: !layer.kind.isStereo,
                        format: { AuraFormat.degrees(Float($0 * 2 - 1) * SpatialCoordinate.maxElevationAngle * 180 / .pi) },
                        onEditingChanged: { editing in if !editing { appState.endLayerDrag() } }
                    )
                }
                .padding(AuraTheme.Spacing.md)
                .spatialGlassCard(tint: layer.color, cornerRadius: AuraTheme.Radius.panel, intensity: 0.6)
                .disabled(layer.isMuted)
                .opacity(layer.isMuted ? 0.45 : 1)
                .overlay(alignment: .center) {
                    if layer.isMuted {
                        Button {
                            appState.toggleMute(layer.id)
                        } label: {
                            Label("Unmute \(layer.name)", systemImage: "speaker.wave.2.fill")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, AuraTheme.Spacing.md)
                                .frame(minHeight: AuraTheme.Metrics.minTouchTarget)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(layer.color.opacity(0.85))
                    }
                }
            }

            VStack(alignment: .leading, spacing: AuraTheme.Spacing.xs) {
                TactileSlider(
                    "Space Reverb",
                    value: Binding(
                        get: { Double(appState.selectedPreset.reverbWetMix) },
                        set: { appState.updateReverb(Float($0)) }
                    ),
                    tint: preset.palette.primaryColor,
                    symbolName: "dot.radiowaves.left.and.right"
                )
                Text("Hall reverb shared by every spatialized layer.")
                    .font(.footnote)
                    .foregroundStyle(ink.tertiary)
            }
            .padding(AuraTheme.Spacing.md)
            .spatialGlassCard(tint: preset.palette.primaryColor, cornerRadius: AuraTheme.Radius.panel, intensity: 0.5)
        }
    }

    private func positionCaption(_ p: SpatialCoordinate) -> String {
        String(format: "%@ · %.1f m", AuraFormat.degrees(p.azimuthDegrees), p.distance * SpatialCoordinate.stageRadiusMeters)
    }

    private func binding(_ keyPath: WritableKeyPath<SoundLayerConfig, Float>) -> Binding<Double> {
        let id = selectedLayerID
        let state = appState
        return Binding(
            get: { Double(state.selectedPreset.layers.first { $0.id == id }?[keyPath: keyPath] ?? 0) },
            set: { newValue in
                guard var layer = state.selectedPreset.layers.first(where: { $0.id == id }) else { return }
                layer[keyPath: keyPath] = Float(min(max(newValue, 0), 1))
                state.updateLayer(layer)
            }
        )
    }

    private func elevationBinding(for layer: SoundLayerConfig) -> Binding<Double> {
        let id = layer.id
        let state = appState
        return Binding(
            get: { Double(((state.selectedPreset.layers.first { $0.id == id }?.position.elevation ?? 0) + 1) / 2) },
            set: { newValue in
                guard let live = state.selectedPreset.layers.first(where: { $0.id == id }) else { return }
                let p = live.position
                let moved = SpatialCoordinate(azimuth: p.azimuth, elevation: Float(newValue) * 2 - 1, distance: p.distance)
                state.moveLayer(id, to: moved)
            }
        )
    }

    /// Readouts that describe what the DSP actually does with `texture`.
    static func textureFormatter(for kind: SynthLayerKind) -> (Double) -> String {
        switch kind {
        case .binauralPulse:
            // BinauralPulseGenerator: beat = 4 + texture × 36 Hz.
            return { AuraFormat.hertz(Float(4 + $0 * 36)) + " beat" }
        case .atmosphere:
            // AtmosphereGenerator crossfades ocean → rain → wind across 0…1.
            return { value in
                switch value {
                case ..<0.2: "Ocean"
                case ..<0.4: "Ocean · Rain"
                case ..<0.6: "Rain"
                case ..<0.8: "Rain · Wind"
                default: "Wind"
                }
            }
        default:
            return AuraFormat.percent
        }
    }
}

// MARK: - Layer selector

private struct LayerSelectorStrip: View {
    @Binding var selectedLayerID: SoundLayerConfig.ID?
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AuraTheme.Spacing.xs) {
                ForEach(appState.selectedPreset.layers) { layer in
                    let selected = layer.id == selectedLayerID
                    HStack(spacing: 0) {
                        Button {
                            withAnimation(AuraTheme.Motion.snappy) { selectedLayerID = layer.id }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: layer.symbolName)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(layer.isMuted ? .white.opacity(0.4) : layer.color)
                                Text(layer.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white.opacity(layer.isMuted ? 0.5 : (selected ? 1 : 0.8)))
                                    .lineLimit(1)
                            }
                            .padding(.leading, 14)
                            .padding(.trailing, 4)
                            .frame(minHeight: AuraTheme.Metrics.minTouchTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(layer.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])

                        Button {
                            appState.toggleMute(layer.id)
                        } label: {
                            Image(systemName: layer.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(layer.isMuted ? 0.5 : 0.85))
                                .frame(width: AuraTheme.Metrics.minTouchTarget, height: AuraTheme.Metrics.minTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(layer.isMuted ? "Unmute \(layer.name)" : "Mute \(layer.name)")
                    }
                    .background(Capsule().fill(selected ? layer.color.opacity(0.22) : .white.opacity(0.06)))
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(selected ? layer.color.opacity(0.7) : .white.opacity(0.12), lineWidth: 1))
                }
            }
        }
        .scrollClipDisabled()
    }
}

#Preview {
    SpatialMixerView()
        .environment(AppState())
        .preferredColorScheme(.dark)
}
