//
//  SaveMixSheet.swift
//  AuraSonic
//
//  Names the current arrangement and persists it as a `SavedSoundscape`.
//

import SwiftData
import SwiftUI

struct SaveMixSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var name = ""
    @State private var saveError: String?
    @FocusState private var isNameFocused: Bool

    var body: some View {
        let ink = AuraTheme.Ink(contrast: contrast)
        let preset = appState.selectedPreset
        let palette = preset.palette

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AuraTheme.Spacing.lg) {
                    HStack(spacing: AuraTheme.Spacing.md) {
                        PaletteOrb(palette: palette, size: 56, isGlowing: true)
                        VStack(alignment: .leading, spacing: AuraTheme.Spacing.xxs) {
                            Text(preset.isCustom ? preset.title : "Based on \(preset.title)")
                                .font(.headline)
                                .foregroundStyle(ink.primary)
                            Text("\(preset.activeLayerCount) active layers · \(AuraFormat.hertz(preset.baseFrequency)) root · reverb \(AuraFormat.percent(Double(preset.reverbWetMix)))")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(ink.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)

                    VStack(alignment: .leading, spacing: AuraTheme.Spacing.xs) {
                        Text("Name")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink.secondary)
                        TextField("\(preset.title) Mix", text: $name)
                            .font(.body)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .focused($isNameFocused)
                            .onSubmit(save)
                            .padding(.horizontal, AuraTheme.Spacing.md)
                            .frame(minHeight: 50)
                            .background(RoundedRectangle(cornerRadius: AuraTheme.Radius.control, style: .continuous).fill(ink.fill))
                            .overlay(RoundedRectangle(cornerRadius: AuraTheme.Radius.control, style: .continuous).strokeBorder(palette.primaryColor.opacity(isNameFocused ? 0.7 : 0.2), lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: AuraTheme.Spacing.xs) {
                        Text("Layers")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink.secondary)
                        ForEach(preset.layers) { layer in
                            LayerPreviewRow(layer: layer)
                        }
                    }

                    if let saveError {
                        Label(saveError, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(AuraTheme.Palette.signalAmber)
                    }
                }
                .padding(AuraTheme.Spacing.lg)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Save Mix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }

    private func save() {
        let saved = appState.makeSavedSoundscape(named: name)
        modelContext.insert(saved)
        do {
            try modelContext.save()
            appState.confirmMixSaved(saved)
        } catch {
            modelContext.delete(saved)
            saveError = "Couldn’t save this mix. \(error.localizedDescription)"
        }
    }
}

private struct LayerPreviewRow: View {
    let layer: SoundLayerConfig

    var body: some View {
        HStack(spacing: AuraTheme.Spacing.sm) {
            Image(systemName: layer.isMuted ? "speaker.slash.fill" : layer.symbolName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(layer.isMuted ? .white.opacity(0.4) : layer.color)
                .frame(width: 22)
            Text(layer.name)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(layer.isMuted ? 0.45 : 0.9))
            Spacer()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(layer.color.opacity(layer.isMuted ? 0.25 : 0.9))
                        .frame(width: proxy.size.width * CGFloat(layer.gain))
                }
            }
            .frame(width: 72, height: 4)
            Text(layer.isMuted ? "Muted" : AuraFormat.percent(Double(layer.gain)))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 52, alignment: .trailing)
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layer.name)
        .accessibilityValue(layer.isMuted ? "Muted" : "Gain \(AuraFormat.percent(Double(layer.gain)))")
    }
}
