//
//  PersistenceModels.swift
//  AuraSonic
//
//  SwiftData persistence for user mixes and listening history. Complex value
//  types (`[SoundLayerConfig]`, `SoundPalette`) are stored as JSON blobs so the
//  schema stays flat, migration-friendly and independent of SIMD layout.
//

import Foundation
import SwiftData

// MARK: - SavedSoundscape

@Model
public final class SavedSoundscape {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var basePresetId: String
    public var createdAt: Date
    public var updatedAt: Date
    public var reverbWetMix: Float
    public var baseFrequency: Float
    /// JSON-encoded `[SoundLayerConfig]`.
    public var layersData: Data
    /// JSON-encoded `SoundPalette`.
    public var paletteData: Data

    public init(
        id: UUID = UUID(),
        name: String,
        basePresetId: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        reverbWetMix: Float,
        baseFrequency: Float,
        layersData: Data,
        paletteData: Data
    ) {
        self.id = id
        self.name = name
        self.basePresetId = basePresetId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.reverbWetMix = reverbWetMix
        self.baseFrequency = baseFrequency
        self.layersData = layersData
        self.paletteData = paletteData
    }

    /// Captures a (possibly edited) preset as a new saved mix.
    ///
    /// - Parameter basePresetId: The built-in preset the mix derives from.
    ///   When omitted it is resolved from `preset` (its own id for built-ins,
    ///   or the catalog entry sharing its palette for custom presets).
    public convenience init(name: String, preset: SoundscapePreset, basePresetId: String? = nil) {
        self.init(
            name: name,
            basePresetId: basePresetId ?? SavedSoundscape.resolveBasePresetID(for: preset),
            reverbWetMix: preset.reverbWetMix,
            baseFrequency: preset.baseFrequency,
            layersData: SavedSoundscape.encode(preset.layers),
            paletteData: SavedSoundscape.encode(preset.palette)
        )
    }

    // MARK: Conversion

    /// The decoded layers; falls back to the base preset's layers if the blob
    /// is unreadable (e.g. a future schema wrote it).
    public var layers: [SoundLayerConfig] {
        get {
            (try? JSONDecoder().decode([SoundLayerConfig].self, from: layersData))
                ?? basePreset.layers
        }
        set {
            layersData = SavedSoundscape.encode(newValue)
            updatedAt = .now
        }
    }

    public var palette: SoundPalette {
        get {
            (try? JSONDecoder().decode(SoundPalette.self, from: paletteData))
                ?? basePreset.palette
        }
        set {
            paletteData = SavedSoundscape.encode(newValue)
            updatedAt = .now
        }
    }

    /// The built-in preset this mix was derived from.
    public var basePreset: SoundscapePreset {
        SoundscapePreset.preset(withID: basePresetId) ?? SoundscapePreset.catalog[0]
    }

    /// Identifier used for the runtime preset built from this mix.
    public var presetIdentifier: String { SavedSoundscape.customPrefix + id.uuidString }

    /// Runtime preset that the audio engine and UI can consume directly.
    public func makePreset() -> SoundscapePreset {
        let base = basePreset
        return SoundscapePreset(
            id: presetIdentifier,
            title: name,
            subtitle: "Custom mix · based on \(base.title)",
            moodTag: base.moodTag,
            bpmPulse: base.bpmPulse,
            baseFrequency: baseFrequency,
            reverbWetMix: reverbWetMix,
            palette: palette,
            layers: layers,
            isCustom: true
        )
    }

    /// Overwrites this mix with the state of `preset` (keeps identity/name).
    public func update(from preset: SoundscapePreset) {
        reverbWetMix = preset.reverbWetMix
        baseFrequency = preset.baseFrequency
        layersData = SavedSoundscape.encode(preset.layers)
        paletteData = SavedSoundscape.encode(preset.palette)
        updatedAt = .now
    }

    // MARK: Helpers

    public static let customPrefix = "custom-"

    /// Built-in presets resolve to themselves; custom presets resolve to the
    /// catalog entry whose palette they inherited (palettes are not user-edited).
    public static func resolveBasePresetID(for preset: SoundscapePreset) -> String {
        guard preset.isCustom else { return preset.id }
        return SoundscapePreset.catalog.first { $0.palette == preset.palette }?.id
            ?? SoundscapePreset.catalog[0].id
    }

    static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)) ?? Data()
    }
}

// MARK: - ListeningSession

@Model
public final class ListeningSession {
    @Attribute(.unique) public var id: UUID
    public var presetId: String
    public var presetTitle: String
    public var startedAt: Date
    public var durationSeconds: Double
    /// Mean `AudioMetrics.overallEnergy` across the session (`0...1`).
    public var averageEnergy: Float
    /// Loudest observed RMS level in dBFS.
    public var peakDecibels: Float

    public init(
        id: UUID = UUID(),
        presetId: String,
        presetTitle: String,
        startedAt: Date,
        durationSeconds: Double,
        averageEnergy: Float,
        peakDecibels: Float
    ) {
        self.id = id
        self.presetId = presetId
        self.presetTitle = presetTitle
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
        self.averageEnergy = averageEnergy
        self.peakDecibels = peakDecibels
    }

    /// Builds a record from the Sendable summary `AppState` emits.
    public convenience init(summary: ListeningSessionSummary) {
        self.init(
            id: summary.id,
            presetId: summary.presetId,
            presetTitle: summary.presetTitle,
            startedAt: summary.startedAt,
            durationSeconds: summary.durationSeconds,
            averageEnergy: summary.averageEnergy,
            peakDecibels: summary.peakDecibels
        )
    }

    public var endedAt: Date { startedAt.addingTimeInterval(durationSeconds) }
    public var durationMinutes: Double { durationSeconds / 60 }
}

// MARK: - Sendable session summary

/// Value snapshot of a listening session. `AppState` produces these on the
/// main actor; the persistence layer turns them into `ListeningSession` rows.
public struct ListeningSessionSummary: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var presetId: String
    public var presetTitle: String
    public var startedAt: Date
    public var durationSeconds: Double
    public var averageEnergy: Float
    public var peakDecibels: Float

    public init(id: UUID = UUID(), presetId: String, presetTitle: String, startedAt: Date, durationSeconds: Double, averageEnergy: Float, peakDecibels: Float) {
        self.id = id
        self.presetId = presetId
        self.presetTitle = presetTitle
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
        self.averageEnergy = averageEnergy
        self.peakDecibels = peakDecibels
    }
}

// MARK: - Schema

public enum AuraSonicSchema {
    /// All persistent model types, for `ModelContainer(for:)`.
    public static var models: [any PersistentModel.Type] { [SavedSoundscape.self, ListeningSession.self] }
}
