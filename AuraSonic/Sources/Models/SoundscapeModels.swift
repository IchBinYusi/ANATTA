//
//  SoundscapeModels.swift
//  AuraSonic
//
//  Pure, Sendable value models shared by the audio engine, the Metal renderer
//  and the SwiftUI layer. Nothing in this file touches an actor or a framework
//  object with reference semantics, so every type can cross isolation domains
//  (main actor ⇄ audio render thread ⇄ Metal completion handlers) freely.
//

import AVFoundation
import Foundation
import SwiftUI
import simd

// MARK: - Color Helpers

public extension SIMD3 where Scalar == Float {
    /// Creates an sRGB triple (0...1) from a `#RRGGBB` / `RRGGBB` hex string.
    /// Malformed input resolves to mid-grey instead of trapping.
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            self.init(0.5, 0.5, 0.5)
            return
        }
        self.init(
            Float((value >> 16) & 0xFF) / 255,
            Float((value >> 8) & 0xFF) / 255,
            Float(value & 0xFF) / 255
        )
    }

    /// `#RRGGBB` representation of an sRGB triple.
    var hexString: String {
        let c = simd_clamp(self, SIMD3(repeating: 0), SIMD3(repeating: 1))
        return String(format: "#%02X%02X%02X", Int((c.x * 255).rounded()), Int((c.y * 255).rounded()), Int((c.z * 255).rounded()))
    }

    /// sRGB → linear-light conversion (exact piecewise transfer function).
    /// The Metal orb shades in linear light and re-encodes itself.
    var linearized: SIMD3<Float> {
        func channel(_ c: Float) -> Float {
            c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
        }
        return SIMD3(channel(x), channel(y), channel(z))
    }

    /// Linear blend helper for palette derivations.
    func mixed(with other: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        simd_mix(self, other, SIMD3(repeating: t))
    }
}

public extension Color {
    /// SwiftUI color from an sRGB `SIMD3<Float>` triple.
    init(rgb: SIMD3<Float>, opacity: Double = 1) {
        self.init(.sRGB, red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z), opacity: opacity)
    }

    /// SwiftUI color from a `#RRGGBB` string.
    init(hex: String, opacity: Double = 1) {
        self.init(rgb: SIMD3<Float>(hex: hex), opacity: opacity)
    }
}

// MARK: - SoundPalette

/// Luminous energy palette for a soundscape. All channels are stored as sRGB
/// (0...1) so they round-trip through `Codable`/SwiftData losslessly.
public struct SoundPalette: Sendable, Hashable, Codable {
    public var primary: SIMD3<Float>
    public var secondary: SIMD3<Float>
    public var accent: SIMD3<Float>
    public var glow: SIMD3<Float>
    public var backgroundTop: SIMD3<Float>
    public var backgroundBottom: SIMD3<Float>

    public init(
        primary: SIMD3<Float>,
        secondary: SIMD3<Float>,
        accent: SIMD3<Float>,
        glow: SIMD3<Float>,
        backgroundTop: SIMD3<Float>,
        backgroundBottom: SIMD3<Float>
    ) {
        self.primary = primary
        self.secondary = secondary
        self.accent = accent
        self.glow = glow
        self.backgroundTop = backgroundTop
        self.backgroundBottom = backgroundBottom
    }

    /// Convenience hex initializer used by the authored catalog.
    public init(primary: String, secondary: String, accent: String, glow: String, backgroundTop: String, backgroundBottom: String) {
        self.init(
            primary: SIMD3(hex: primary),
            secondary: SIMD3(hex: secondary),
            accent: SIMD3(hex: accent),
            glow: SIMD3(hex: glow),
            backgroundTop: SIMD3(hex: backgroundTop),
            backgroundBottom: SIMD3(hex: backgroundBottom)
        )
    }

    // SwiftUI helpers
    public var primaryColor: Color { Color(rgb: primary) }
    public var secondaryColor: Color { Color(rgb: secondary) }
    public var accentColor: Color { Color(rgb: accent) }
    public var glowColor: Color { Color(rgb: glow) }
    public var backgroundTopColor: Color { Color(rgb: backgroundTop) }
    public var backgroundBottomColor: Color { Color(rgb: backgroundBottom) }

    /// Vertical obsidian backdrop gradient.
    public var backgroundGradient: LinearGradient {
        LinearGradient(colors: [backgroundTopColor, backgroundBottomColor], startPoint: .top, endPoint: .bottom)
    }

    /// Linear-light RGBA vectors for GPU uniforms.
    public func linearRGBA(_ channel: KeyPath<SoundPalette, SIMD3<Float>>, alpha: Float = 1) -> SIMD4<Float> {
        let c = self[keyPath: channel].linearized
        return SIMD4(c.x, c.y, c.z, alpha)
    }

    /// Deep Obsidian Void base used when no preset palette applies.
    public static let obsidianVoid = SoundPalette(
        primary: "#5B7CFF", secondary: "#2A2F5A", accent: "#9AD8FF", glow: "#3C5BFF",
        backgroundTop: "#0C101C", backgroundBottom: "#05060B"
    )
}

// MARK: - SpatialCoordinate

/// Position of a sound layer around the listener.
///
/// * `azimuth` — radians, `-π...π`. `0` is straight ahead, positive is to the
///   listener's right, `±π` is directly behind.
/// * `elevation` — normalized `-1...1` (maps to ±60° of elevation).
/// * `distance` — normalized `0.15...1.0` (maps to `0.15...1.0 × stageRadiusMeters`).
///
/// The 2D "stage" projection used by the perspective mixer places the listener
/// at the center, "ahead" towards the top (`stageY = -1`), right towards `+X`.
public struct SpatialCoordinate: Sendable, Hashable, Codable {
    public static let minimumDistance: Float = 0.15
    public static let maximumDistance: Float = 1.0
    /// Radius of the virtual stage in meters at `distance == 1`.
    public static let stageRadiusMeters: Float = 4.0
    /// Maximum elevation angle (radians) represented by `elevation == ±1`.
    public static let maxElevationAngle: Float = .pi / 3

    public var azimuth: Float
    public var elevation: Float
    public var distance: Float

    public init(azimuth: Float, elevation: Float = 0, distance: Float) {
        self.azimuth = SpatialCoordinate.wrapAngle(azimuth)
        self.elevation = simd_clamp(elevation, -1, 1)
        self.distance = simd_clamp(distance, Self.minimumDistance, Self.maximumDistance)
    }

    /// Convenience: azimuth expressed in degrees.
    public init(degrees: Float, elevation: Float = 0, distance: Float) {
        self.init(azimuth: degrees * .pi / 180, elevation: elevation, distance: distance)
    }

    /// Inverse of the stage projection — used when the user drags a node in
    /// the mixer. `stageX`/`stageY` are normalized `-1...1` (radius 1 = edge).
    public init(stageX: Float, stageY: Float, elevation: Float = 0) {
        let radius = (stageX * stageX + stageY * stageY).squareRoot()
        let azimuth = radius < 1e-5 ? 0 : atan2f(stageX, -stageY)
        self.init(azimuth: azimuth, elevation: elevation, distance: radius)
    }

    public static let front = SpatialCoordinate(azimuth: 0, distance: 0.45)

    /// Elevation in radians.
    public var elevationAngle: Float { elevation * Self.maxElevationAngle }

    /// Azimuth in degrees (`-180...180`).
    public var azimuthDegrees: Float { azimuth * 180 / .pi }

    /// Cartesian listener-space position in meters following the
    /// `AVAudioEnvironmentNode` convention (right-handed, +X right, +Y up,
    /// listener faces −Z).
    public var cartesian: SIMD3<Float> {
        let r = distance * Self.stageRadiusMeters
        let el = elevationAngle
        let horizontal = r * cosf(el)
        return SIMD3(horizontal * sinf(azimuth), r * sinf(el), -horizontal * cosf(azimuth))
    }

    /// Position for `AVAudio3DMixing.position`.
    public var audioPoint: AVAudio3DPoint {
        let p = cartesian
        return AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
    }

    /// Normalized 2D stage projection (`-1...1`), listener at the origin,
    /// "ahead" at the top (negative Y, matching SwiftUI's coordinate space).
    public var stageX: Float { sinf(azimuth) * distance }
    public var stageY: Float { -cosf(azimuth) * distance }
    public var stagePoint: SIMD2<Float> { SIMD2(stageX, stageY) }

    /// Perspective depth cue for the tilted 3D mixer: nodes behind the
    /// listener appear smaller/dimmer. `0.6...1.25`.
    public var perspectiveScale: Float {
        let depth = (stageY + 1) * 0.5 // 0 front … 1 back
        return 1.25 - depth * 0.45 + elevation * 0.08
    }

    /// Constant-power stereo pan (`-1...1`) derived from the azimuth. Used by
    /// layers that bypass HRTF spatialization (the binaural pulse).
    public var stereoPan: Float { simd_clamp(sinf(azimuth), -1, 1) }

    /// Wraps any angle into `-π...π`.
    public static func wrapAngle(_ angle: Float) -> Float {
        guard angle.isFinite else { return 0 }
        var a = fmodf(angle + .pi, 2 * .pi)
        if a < 0 { a += 2 * .pi }
        return a - .pi
    }
}

// MARK: - SynthLayerKind

public enum SynthLayerKind: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Warm resonant harmonic sub-bass & fifths drone.
    case subDrone
    /// Evolving detuned chord pad with slow LFO filter sweep.
    case celestialPad
    /// Filtered pink/brown noise sculptable into rain / ocean / wind.
    case atmosphere
    /// Stochastic pentatonic FM bell sparkles.
    case crystalChimes
    /// Subtle stereo phase-offset focus / meditation pulse.
    case binauralPulse

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .subDrone: "Sub Drone"
        case .celestialPad: "Celestial Pad"
        case .atmosphere: "Atmosphere"
        case .crystalChimes: "Crystal Chimes"
        case .binauralPulse: "Binaural Pulse"
        }
    }

    public var defaultSymbolName: String {
        switch self {
        case .subDrone: "waveform.path"
        case .celestialPad: "sparkles"
        case .atmosphere: "cloud.rain"
        case .crystalChimes: "bell"
        case .binauralPulse: "headphones"
        }
    }

    /// What `SoundLayerConfig.texture` controls for this layer (for UI copy).
    public var textureLabel: String {
        switch self {
        case .subDrone: "Harmonic Spread"
        case .celestialPad: "Chord Color"
        case .atmosphere: "Ocean · Rain · Wind"
        case .crystalChimes: "Density"
        case .binauralPulse: "Beat Rate"
        }
    }

    /// Whether the generator renders a true stereo signal (bypasses HRTF).
    public var isStereo: Bool { self == .binauralPulse }

    /// Stable index (render order, mixer ring order).
    public var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

// MARK: - SoundLayerConfig

public struct SoundLayerConfig: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: SynthLayerKind
    public var name: String
    public var symbolName: String
    /// Linear gain, `0...1`.
    public var gain: Float
    /// Filter brightness, `0...1`.
    public var tone: Float
    /// Layer-specific character, `0...1` (see `SynthLayerKind.textureLabel`).
    public var texture: Float
    public var isMuted: Bool
    public var position: SpatialCoordinate
    public var colorHex: String

    public init(
        id: UUID = UUID(),
        kind: SynthLayerKind,
        name: String? = nil,
        symbolName: String? = nil,
        gain: Float,
        tone: Float,
        texture: Float = 0.5,
        isMuted: Bool = false,
        position: SpatialCoordinate,
        colorHex: String
    ) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.displayName
        self.symbolName = symbolName ?? kind.defaultSymbolName
        self.gain = simd_clamp(gain, 0, 1)
        self.tone = simd_clamp(tone, 0, 1)
        self.texture = simd_clamp(texture, 0, 1)
        self.isMuted = isMuted
        self.position = position
        self.colorHex = colorHex
    }

    public var color: Color { Color(hex: colorHex) }

    /// Gain that actually reaches the mixer.
    public var effectiveGain: Float { isMuted ? 0 : gain }

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, symbolName, gain, tone, texture, isMuted, position, colorHex
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(SynthLayerKind.self, forKey: .kind)
        self.init(
            id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            kind: kind,
            name: try c.decodeIfPresent(String.self, forKey: .name),
            symbolName: try c.decodeIfPresent(String.self, forKey: .symbolName),
            gain: try c.decodeIfPresent(Float.self, forKey: .gain) ?? 0.5,
            tone: try c.decodeIfPresent(Float.self, forKey: .tone) ?? 0.5,
            texture: try c.decodeIfPresent(Float.self, forKey: .texture) ?? 0.5,
            isMuted: try c.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false,
            position: try c.decodeIfPresent(SpatialCoordinate.self, forKey: .position) ?? .front,
            colorHex: try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#9AD8FF"
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(name, forKey: .name)
        try c.encode(symbolName, forKey: .symbolName)
        try c.encode(gain, forKey: .gain)
        try c.encode(tone, forKey: .tone)
        try c.encode(texture, forKey: .texture)
        try c.encode(isMuted, forKey: .isMuted)
        try c.encode(position, forKey: .position)
        try c.encode(colorHex, forKey: .colorHex)
    }
}

// MARK: - SoundscapePreset

public struct SoundscapePreset: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var moodTag: String
    /// Breathing / pulse rate in beats per minute (drives LFOs & envelopes).
    public var bpmPulse: Double
    /// Root frequency in Hz for all tonal layers.
    public var baseFrequency: Float
    /// Environment reverb blend, `0...1`.
    public var reverbWetMix: Float
    public var palette: SoundPalette
    /// At most one layer per `SynthLayerKind` (the engine owns one voice per kind).
    public var layers: [SoundLayerConfig]
    public var isCustom: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        moodTag: String,
        bpmPulse: Double,
        baseFrequency: Float,
        reverbWetMix: Float,
        palette: SoundPalette,
        layers: [SoundLayerConfig],
        isCustom: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.moodTag = moodTag
        self.bpmPulse = bpmPulse
        self.baseFrequency = baseFrequency
        self.reverbWetMix = simd_clamp(reverbWetMix, 0, 1)
        self.palette = palette
        self.layers = layers
        self.isCustom = isCustom
    }

    public func layer(for kind: SynthLayerKind) -> SoundLayerConfig? {
        layers.first { $0.kind == kind }
    }

    /// Returns a copy with `layer` replacing the existing layer of the same id
    /// (or kind, when ids differ), appending it if absent.
    public func replacingLayer(_ layer: SoundLayerConfig) -> SoundscapePreset {
        var copy = self
        if let index = copy.layers.firstIndex(where: { $0.id == layer.id || $0.kind == layer.kind }) {
            copy.layers[index] = layer
        } else {
            copy.layers.append(layer)
        }
        return copy
    }

    /// Pulse frequency in Hz.
    public var pulseHz: Float { Float(bpmPulse / 60) }

    public static func preset(withID id: String) -> SoundscapePreset? {
        catalog.first { $0.id == id }
    }
}

// MARK: - Built-in Catalog

extension SoundscapePreset {
    /// Deterministic layer identifiers so catalog presets stay `Hashable`-stable
    /// across launches (and saved mixes can be diffed against their base).
    private static func stableID(preset: Int, layer: Int) -> UUID {
        let suffix = String(format: "%012X", preset * 16 + layer)
        return UUID(uuidString: "A5A50000-0000-4000-8000-\(suffix)") ?? UUID()
    }

    private static func layers(_ preset: Int, _ specs: [(SynthLayerKind, Float, Float, Float, Bool, SpatialCoordinate, String)]) -> [SoundLayerConfig] {
        specs.enumerated().map { index, spec in
            SoundLayerConfig(
                id: stableID(preset: preset, layer: index),
                kind: spec.0,
                gain: spec.1,
                tone: spec.2,
                texture: spec.3,
                isMuted: spec.4,
                position: spec.5,
                colorHex: spec.6
            )
        }
    }

    public static let obsidianTide = SoundscapePreset(
        id: "obsidian-tide",
        title: "Obsidian Tide",
        subtitle: "Abyssal swells beneath a bioluminescent drizzle",
        moodTag: "Deep Calm",
        bpmPulse: 6,
        baseFrequency: 49,
        reverbWetMix: 0.42,
        palette: SoundPalette(
            primary: "#22D3EE", secondary: "#4338CA", accent: "#A5F3FC", glow: "#0EA5E9",
            backgroundTop: "#0A1020", backgroundBottom: "#05060B"
        ),
        layers: layers(0, [
            (.subDrone, 0.78, 0.32, 0.35, false, SpatialCoordinate(degrees: 0, elevation: -0.35, distance: 0.30), "#22D3EE"),
            (.celestialPad, 0.38, 0.30, 0.20, false, SpatialCoordinate(degrees: -120, elevation: 0.25, distance: 0.72), "#6366F1"),
            (.atmosphere, 0.62, 0.42, 0.18, false, SpatialCoordinate(degrees: 150, elevation: 0.10, distance: 0.85), "#38BDF8"),
            (.crystalChimes, 0.22, 0.55, 0.18, false, SpatialCoordinate(degrees: 55, elevation: 0.55, distance: 0.64), "#A5F3FC"),
            (.binauralPulse, 0.14, 0.25, 0.08, true, SpatialCoordinate(degrees: 0, distance: 0.20), "#818CF8"),
        ])
    )

    public static let solarCorona = SoundscapePreset(
        id: "solar-corona",
        title: "Solar Corona",
        subtitle: "Golden harmonic plasma with a slow coronal shimmer",
        moodTag: "Radiant",
        bpmPulse: 9,
        baseFrequency: 65.41,
        reverbWetMix: 0.36,
        palette: SoundPalette(
            primary: "#FBBF24", secondary: "#DC2626", accent: "#FDBA74", glow: "#F97316",
            backgroundTop: "#140C0A", backgroundBottom: "#07050A"
        ),
        layers: layers(1, [
            (.subDrone, 0.55, 0.55, 0.60, false, SpatialCoordinate(degrees: 0, elevation: -0.20, distance: 0.35), "#F97316"),
            (.celestialPad, 0.72, 0.62, 0.80, false, SpatialCoordinate(degrees: 90, elevation: 0.30, distance: 0.55), "#FBBF24"),
            (.atmosphere, 0.18, 0.70, 0.85, false, SpatialCoordinate(degrees: -150, elevation: 0.40, distance: 0.92), "#FB7185"),
            (.crystalChimes, 0.34, 0.78, 0.35, false, SpatialCoordinate(degrees: -60, elevation: 0.70, distance: 0.70), "#FDE68A"),
            (.binauralPulse, 0.10, 0.40, 0.25, false, SpatialCoordinate(degrees: 0, distance: 0.20), "#FDBA74"),
        ])
    )

    public static let kyotoRain = SoundscapePreset(
        id: "kyoto-rain",
        title: "Kyoto Rain",
        subtitle: "Nocturnal rainfall on cedar eaves, jade bells in the mist",
        moodTag: "Contemplative",
        bpmPulse: 7,
        baseFrequency: 58.27,
        reverbWetMix: 0.48,
        palette: SoundPalette(
            primary: "#34D399", secondary: "#0F766E", accent: "#D1FAE5", glow: "#10B981",
            backgroundTop: "#08130F", backgroundBottom: "#04070A"
        ),
        layers: layers(2, [
            (.subDrone, 0.34, 0.25, 0.30, false, SpatialCoordinate(degrees: 0, elevation: -0.40, distance: 0.40), "#0F766E"),
            (.celestialPad, 0.30, 0.35, 0.45, false, SpatialCoordinate(degrees: 140, elevation: 0.20, distance: 0.80), "#6EE7B7"),
            (.atmosphere, 0.80, 0.58, 0.50, false, SpatialCoordinate(degrees: -30, elevation: 0.60, distance: 0.75), "#A7F3D0"),
            (.crystalChimes, 0.48, 0.62, 0.42, false, SpatialCoordinate(degrees: 70, elevation: 0.35, distance: 0.55), "#D1FAE5"),
            (.binauralPulse, 0.08, 0.20, 0.15, true, SpatialCoordinate(degrees: 0, distance: 0.20), "#34D399"),
        ])
    )

    public static let subzeroAurora = SoundscapePreset(
        id: "subzero-aurora",
        title: "Subzero Aurora",
        subtitle: "Crystalline polar shimmer over a howling ice shelf",
        moodTag: "Ethereal",
        bpmPulse: 5,
        baseFrequency: 73.42,
        reverbWetMix: 0.58,
        palette: SoundPalette(
            primary: "#A78BFA", secondary: "#2DD4BF", accent: "#E0F2FE", glow: "#8B5CF6",
            backgroundTop: "#0D0B1E", backgroundBottom: "#05060B"
        ),
        layers: layers(3, [
            (.subDrone, 0.30, 0.40, 0.70, false, SpatialCoordinate(degrees: 180, elevation: -0.30, distance: 0.50), "#6D28D9"),
            (.celestialPad, 0.55, 0.78, 0.95, false, SpatialCoordinate(degrees: -80, elevation: 0.50, distance: 0.60), "#A78BFA"),
            (.atmosphere, 0.58, 0.66, 0.92, false, SpatialCoordinate(degrees: 110, elevation: 0.25, distance: 0.90), "#99F6E4"),
            (.crystalChimes, 0.52, 0.92, 0.65, false, SpatialCoordinate(degrees: 20, elevation: 0.85, distance: 0.58), "#E0F2FE"),
            (.binauralPulse, 0.10, 0.55, 0.20, true, SpatialCoordinate(degrees: 0, distance: 0.20), "#C4B5FD"),
        ])
    )

    public static let velvetDrift = SoundscapePreset(
        id: "velvet-drift",
        title: "Velvet Drift",
        subtitle: "Analog dusk pads breathing in champagne light",
        moodTag: "Sensual",
        bpmPulse: 8,
        baseFrequency: 55,
        reverbWetMix: 0.40,
        palette: SoundPalette(
            primary: "#FB7185", secondary: "#BE185D", accent: "#FDE68A", glow: "#F472B6",
            backgroundTop: "#150A12", backgroundBottom: "#07050A"
        ),
        layers: layers(4, [
            (.subDrone, 0.50, 0.38, 0.45, false, SpatialCoordinate(degrees: 0, elevation: -0.25, distance: 0.32), "#BE185D"),
            (.celestialPad, 0.70, 0.45, 0.30, false, SpatialCoordinate(degrees: -45, elevation: 0.15, distance: 0.50), "#FB7185"),
            (.atmosphere, 0.24, 0.35, 0.10, false, SpatialCoordinate(degrees: 165, elevation: 0.05, distance: 0.88), "#F9A8D4"),
            (.crystalChimes, 0.20, 0.50, 0.15, false, SpatialCoordinate(degrees: 100, elevation: 0.45, distance: 0.72), "#FDE68A"),
            (.binauralPulse, 0.26, 0.30, 0.05, false, SpatialCoordinate(degrees: 0, distance: 0.20), "#FBCFE8"),
        ])
    )

    public static let neuralFocus = SoundscapePreset(
        id: "neural-focus",
        title: "Neural Focus",
        subtitle: "40 Hz-inspired gamma texture over a crisp minimal drone",
        moodTag: "Deep Work",
        bpmPulse: 12,
        baseFrequency: 110,
        reverbWetMix: 0.22,
        palette: SoundPalette(
            primary: "#3B82F6", secondary: "#34D399", accent: "#A7F3D0", glow: "#2563EB",
            backgroundTop: "#081022", backgroundBottom: "#04060B"
        ),
        layers: layers(5, [
            (.subDrone, 0.42, 0.48, 0.20, false, SpatialCoordinate(degrees: 0, elevation: -0.15, distance: 0.28), "#2563EB"),
            (.celestialPad, 0.26, 0.40, 0.55, false, SpatialCoordinate(degrees: -100, elevation: 0.20, distance: 0.70), "#60A5FA"),
            (.atmosphere, 0.20, 0.30, 0.25, false, SpatialCoordinate(degrees: 160, elevation: 0.00, distance: 0.95), "#6EE7B7"),
            (.crystalChimes, 0.12, 0.70, 0.08, false, SpatialCoordinate(degrees: 75, elevation: 0.50, distance: 0.66), "#A7F3D0"),
            (.binauralPulse, 0.46, 0.45, 1.00, false, SpatialCoordinate(degrees: 0, distance: 0.20), "#34D399"),
        ])
    )

    /// The six authored built-in soundscapes, in display order.
    public static let catalog: [SoundscapePreset] = [
        obsidianTide, solarCorona, kyotoRain, subzeroAurora, velvetDrift, neuralFocus,
    ]
}

// MARK: - Runtime Telemetry Values

public struct AudioMetrics: Sendable, Equatable {
    public static let bandCount = 32

    /// 32 perceptually spaced bands, normalized `0...1`, visually smoothed.
    public var spectrum: [Float]
    public var rmsLevel: Float
    public var peakLevel: Float
    public var bassEnergy: Float
    public var midEnergy: Float
    public var trebleEnergy: Float
    public var layerLevels: [SynthLayerKind: Float]
    /// Full-scale RMS in dBFS (`-120...0`).
    public var decibels: Float
    public var sampleRate: Double

    public init(
        spectrum: [Float] = Array(repeating: 0, count: AudioMetrics.bandCount),
        rmsLevel: Float = 0,
        peakLevel: Float = 0,
        bassEnergy: Float = 0,
        midEnergy: Float = 0,
        trebleEnergy: Float = 0,
        layerLevels: [SynthLayerKind: Float] = [:],
        decibels: Float = -120,
        sampleRate: Double = 48_000
    ) {
        self.spectrum = spectrum
        self.rmsLevel = rmsLevel
        self.peakLevel = peakLevel
        self.bassEnergy = bassEnergy
        self.midEnergy = midEnergy
        self.trebleEnergy = trebleEnergy
        self.layerLevels = layerLevels
        self.decibels = decibels
        self.sampleRate = sampleRate
    }

    public static let silent = AudioMetrics()

    /// Single scalar "energy" useful for halos and session averages.
    public var overallEnergy: Float {
        simd_clamp(bassEnergy * 0.45 + midEnergy * 0.35 + trebleEnergy * 0.20, 0, 1)
    }
}

public struct MotionVector: Sendable, Equatable {
    /// Forward/back tilt, normalized `-1...1`.
    public var pitch: Float
    /// Left/right tilt, normalized `-1...1`.
    public var roll: Float
    /// Heading relative to calibration, radians `-π...π`.
    public var yaw: Float
    /// `true` when values come from real device-motion hardware.
    public var isHardwareActive: Bool

    public init(pitch: Float = 0, roll: Float = 0, yaw: Float = 0, isHardwareActive: Bool = false) {
        self.pitch = pitch
        self.roll = roll
        self.yaw = yaw
        self.isHardwareActive = isHardwareActive
    }

    public static let zero = MotionVector()

    /// `(roll, pitch)` packed as the shader's `tilt` uniform (x = horizontal).
    public var tilt: SIMD2<Float> { SIMD2(roll, pitch) }
}

public struct RenderTelemetry: Sendable, Equatable {
    public var fps: Double
    public var gpuFrameTimeMs: Double
    public var activeShaderName: String
    public var isMetalActive: Bool

    public init(fps: Double = 0, gpuFrameTimeMs: Double = 0, activeShaderName: String = "—", isMetalActive: Bool = false) {
        self.fps = fps
        self.gpuFrameTimeMs = gpuFrameTimeMs
        self.activeShaderName = activeShaderName
        self.isMetalActive = isMetalActive
    }

    public static let idle = RenderTelemetry()
}
