//
//  LibraryView.swift
//  AuraSonic
//
//  Featured 3D carousel of the built-in worlds + the user's saved mixes
//  (SwiftData). Uses a `List` so saved mixes get native swipe-to-delete.
//

import SwiftData
import SwiftUI

struct LibraryView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedSoundscape.updatedAt, order: .reverse) private var savedMixes: [SavedSoundscape]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WorldCarousel()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } header: {
                    SectionHeader(title: "Worlds", detail: "\(SoundscapePreset.catalog.count) authored soundscapes")
                }

                Section {
                    if savedMixes.isEmpty {
                        EmptyMixesView {
                            appState.selectedTab = .mixer
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(savedMixes) { mix in
                            SavedMixRow(mix: mix, isActive: appState.selectedPreset.id == mix.presetIdentifier) {
                                appState.selectPreset(mix.makePreset())
                            }
                            .listRowBackground(Color.white.opacity(0.05))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    delete(mix)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    SectionHeader(title: "Your Mixes", detail: savedMixes.isEmpty ? nil : "\(savedMixes.count) saved")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background {
                NebulaBackgroundView(reactivity: 0.4, isActive: appState.selectedTab == .library)
                    .ignoresSafeArea()
            }
            .navigationTitle("Library")
        }
    }

    private func delete(_ mix: SavedSoundscape) {
        withAnimation {
            modelContext.delete(mix)
            try? modelContext.save()
        }
    }
}

// MARK: - Section header

private struct SectionHeader: View {
    var title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .textCase(nil)
        .padding(.top, AuraTheme.Spacing.xs)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - World carousel

private struct WorldCarousel: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tiltDegrees = reduceMotion ? 0.0 : -22.0
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: AuraTheme.Spacing.md) {
                ForEach(SoundscapePreset.catalog) { preset in
                    WorldCard(
                        preset: preset,
                        isSelected: appState.selectedPreset.id == preset.id,
                        isPlaying: appState.selectedPreset.id == preset.id && appState.isPlaying,
                        onSelect: { appState.selectPreset(preset) },
                        onListen: {
                            appState.selectPreset(preset)
                            appState.startPlayback()
                            appState.selectedTab = .sanctuary
                        }
                    )
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .rotation3DEffect(
                                .degrees(phase.value * tiltDegrees),
                                axis: (x: 0, y: 1, z: 0),
                                anchor: phase.value < 0 ? .trailing : .leading,
                                perspective: 0.5
                            )
                            .scaleEffect(phase.isIdentity ? 1 : 0.9)
                            .opacity(phase.isIdentity ? 1 : 0.65)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, AuraTheme.Spacing.md)
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, AuraTheme.Spacing.gutter, for: .scrollContent)
        .scrollClipDisabled()
    }
}

private struct WorldCard: View {
    let preset: SoundscapePreset
    let isSelected: Bool
    let isPlaying: Bool
    let onSelect: () -> Void
    let onListen: () -> Void

    var body: some View {
        let palette = preset.palette
        VStack(alignment: .leading, spacing: 0) {
            WorldVisual(palette: palette, isPlaying: isPlaying)
                .frame(height: 170)
                .overlay(alignment: .topLeading) {
                    if isSelected {
                        Label(isPlaying ? "Playing" : "Selected", systemImage: isPlaying ? "waveform" : "checkmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(AuraTheme.Spacing.sm)
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                    }
                }

            VStack(alignment: .leading, spacing: AuraTheme.Spacing.xs) {
                Text(preset.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(preset.subtitle)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(2, reservesSpace: true)
                HStack(spacing: AuraTheme.Spacing.sm) {
                    Label("\(preset.layers.count)", systemImage: "square.stack.3d.up")
                    Label(AuraFormat.hertz(preset.baseFrequency), systemImage: "tuningfork")
                    Label("\(Int(preset.bpmPulse)) BPM", systemImage: "wind")
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(palette.accentColor)
                .labelStyle(CompactLabelStyle())
                .padding(.top, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(preset.layers.count) layers, root \(AuraFormat.hertz(preset.baseFrequency)), breathing pulse \(Int(preset.bpmPulse)) per minute")

                HStack {
                    Text(preset.moodTag)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Button(action: onListen) {
                        Image(systemName: "play.fill")
                            .font(.body.weight(.bold))
                            .foregroundStyle(AuraTheme.Palette.obsidian)
                            .frame(width: AuraTheme.Metrics.minTouchTarget, height: AuraTheme.Metrics.minTouchTarget)
                            .background(Circle().fill(palette.primaryColor))
                            .shadow(color: palette.glowColor.opacity(0.6), radius: 8)
                    }
                    .buttonStyle(PressScaleButtonStyle())
                    .accessibilityLabel("Listen to \(preset.title)")
                }
            }
            .padding(AuraTheme.Spacing.md)
        }
        .frame(width: 264)
        .spatialGlassCard(tint: palette.primaryColor, cornerRadius: AuraTheme.Radius.card, intensity: isSelected ? 0.9 : 0.55)
        .overlay(
            RoundedRectangle(cornerRadius: AuraTheme.Radius.card, style: .continuous)
                .strokeBorder(palette.primaryColor.opacity(isSelected ? 0.7 : 0), lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: AuraTheme.Radius.card, style: .continuous))
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(preset.title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityHint("Double-tap to select this world.")
        .accessibilityAction(.default, onSelect)
    }
}

/// Layered radial "planet" preview built from the palette.
private struct WorldVisual: View {
    let palette: SoundPalette
    let isPlaying: Bool

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack {
                palette.backgroundGradient
                Circle()
                    .fill(palette.secondaryColor.opacity(0.55))
                    .frame(width: w * 0.9)
                    .blur(radius: 40)
                    .offset(x: -w * 0.3, y: h * 0.25)
                Circle()
                    .fill(palette.glowColor.opacity(0.45))
                    .frame(width: w * 0.6)
                    .blur(radius: 34)
                    .offset(x: w * 0.32, y: -h * 0.2)
                PaletteOrb(palette: palette, size: min(w, h) * 0.56, isGlowing: isPlaying)
                Circle()
                    .strokeBorder(palette.accentColor.opacity(0.25), lineWidth: 0.75)
                    .frame(width: min(w, h) * 0.82)
                    .scaleEffect(x: 1.35, y: 0.42)
                    .rotationEffect(.degrees(-12))
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: - Saved mixes

private struct SavedMixRow: View {
    let mix: SavedSoundscape
    let isActive: Bool
    let onLoad: () -> Void

    var body: some View {
        let palette = mix.palette
        HStack(spacing: AuraTheme.Spacing.sm) {
            PaletteOrb(palette: palette, size: 36, isGlowing: isActive)
            VStack(alignment: .leading, spacing: 2) {
                Text(mix.name)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("Based on \(mix.basePreset.title) · \(mix.updatedAt.formatted(.relative(presentation: .named)))")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: AuraTheme.Spacing.xs)
            Button(action: onLoad) {
                Image(systemName: isActive ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(palette.primaryColor)
                    .frame(width: AuraTheme.Metrics.minTouchTarget, height: AuraTheme.Metrics.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isActive ? "\(mix.name) loaded" : "Load \(mix.name)")
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Swipe left to delete.")
    }
}

private struct EmptyMixesView: View {
    let openMixer: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No saved mixes yet", systemImage: "slider.horizontal.below.square.and.square.filled")
        } description: {
            Text("Place layers around you in the Spatial Mixer, then save the arrangement to keep it here.")
        } actions: {
            Button(action: openMixer) {
                Text("Open Spatial Mixer")
                    .fontWeight(.semibold)
                    .frame(minHeight: AuraTheme.Metrics.minTouchTarget)
            }
            .buttonStyle(.borderedProminent)
        }
        .foregroundStyle(.white)
    }
}

#Preview {
    LibraryView()
        .environment(AppState())
        .modelContainer(for: AuraSonicSchema.models, inMemory: true)
        .preferredColorScheme(.dark)
}
