//
//  AuraTheme.swift
//  AuraSonic
//
//  Semantic design tokens for the "Deep Spatial Glass" identity: spacing,
//  radii, adaptive colors, typography and motion. Views reference these
//  tokens instead of literals so contrast, rhythm and motion stay coherent.
//

import SwiftUI

public enum AuraTheme {

    // MARK: - Spacing (4-pt rhythm)

    public enum Spacing {
        public static let xxs: CGFloat = 4
        public static let xs: CGFloat = 8
        public static let sm: CGFloat = 12
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 20
        public static let xl: CGFloat = 28
        public static let xxl: CGFloat = 40
        /// Standard horizontal screen gutter.
        public static let gutter: CGFloat = 20
    }

    // MARK: - Corner radii (continuous)

    public enum Radius {
        public static let chip: CGFloat = 14
        public static let control: CGFloat = 18
        public static let card: CGFloat = 24
        public static let panel: CGFloat = 28
        public static let dock: CGFloat = 34
    }

    // MARK: - Hit targets

    public enum Metrics {
        /// HIG minimum interactive size.
        public static let minTouchTarget: CGFloat = 44
        public static let primaryControl: CGFloat = 72
        public static let hairline: CGFloat = 1
    }

    // MARK: - Colors

    public enum Palette {
        /// Deep obsidian void (`LaunchBackground`).
        public static let obsidian = Color(hex: "#05060B")
        /// Slightly raised obsidian for grouped surfaces.
        public static let obsidianRaised = Color(hex: "#0C101C")
        /// Brand accent (`AccentColor`).
        public static let luminousCyan = Color(hex: "#38E8FF")
        public static let signalGreen = Color(hex: "#4ADE80")
        public static let signalAmber = Color(hex: "#FBBF24")
        public static let signalRed = Color(hex: "#F87171")
    }

    /// Text and stroke colors that adapt to *Increase Contrast*.
    public struct Ink: Sendable {
        public let primary: Color
        public let secondary: Color
        public let tertiary: Color
        public let hairline: Color
        public let fill: Color

        public init(contrast: ColorSchemeContrast) {
            let high = contrast == .increased
            primary = .white
            secondary = .white.opacity(high ? 0.86 : 0.70)
            tertiary = .white.opacity(high ? 0.72 : 0.50)
            hairline = .white.opacity(high ? 0.34 : 0.14)
            fill = .white.opacity(high ? 0.16 : 0.07)
        }
    }

    // MARK: - Glass strokes

    /// Specular top-left → shadowed bottom-right edge for glass surfaces.
    public static func glassStroke(tint: Color = .white, contrast: ColorSchemeContrast = .standard) -> LinearGradient {
        let boost = contrast == .increased ? 1.6 : 1.0
        return LinearGradient(
            stops: [
                .init(color: .white.opacity(0.42 * boost), location: 0),
                .init(color: tint.opacity(0.22 * boost), location: 0.35),
                .init(color: .white.opacity(0.05 * boost), location: 0.65),
                .init(color: tint.opacity(0.28 * boost), location: 1),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Motion

    public enum Motion {
        public static let snappy: Animation = .snappy(duration: 0.28)
        public static let smooth: Animation = .smooth(duration: 0.45)
        /// Physical, slightly under-damped spring for spatial objects.
        public static let spatial: Animation = .spring(response: 0.55, dampingFraction: 0.78)
        /// Soft settle used when a node is released on the stage.
        public static let settle: Animation = .interpolatingSpring(stiffness: 170, damping: 19)
        /// Slow palette crossfade between soundscape worlds.
        public static let paletteGlide: Animation = .easeInOut(duration: 0.9)

        /// Returns a plain short fade when Reduce Motion is enabled.
        public static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
            reduceMotion ? .easeInOut(duration: 0.2) : animation
        }
    }
}

// MARK: - Typography

public extension Font {
    /// Hero titles (soundscape names).
    static let auraHero = Font.system(.largeTitle, design: .rounded, weight: .semibold)
    static let auraTitle = Font.system(.title2, design: .rounded, weight: .semibold)
    static let auraHeadline = Font.system(.headline, design: .rounded)
    /// Live telemetry readouts (always tabular digits at call sites).
    static let auraMetric = Font.system(.title3, design: .rounded, weight: .semibold)
    static let auraMetricLarge = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static let auraMono = Font.system(.footnote, design: .monospaced)
}

// MARK: - Formatting

public enum AuraFormat {
    public static func decibels(_ value: Float) -> String {
        guard value.isFinite, value > -119 else { return "−∞ dB" }
        return String(format: "%.0f dB", value).replacingOccurrences(of: "-", with: "−")
    }

    public static func percent(_ value: Double) -> String {
        "\(Int((min(max(value, 0), 1) * 100).rounded()))%"
    }

    public static func hertz(_ value: Float) -> String {
        value >= 100 ? String(format: "%.0f Hz", value) : String(format: "%.1f Hz", value)
    }

    public static func signed(_ value: Float, digits: Int = 2) -> String {
        let s = String(format: "%+.\(digits)f", value)
        return s.replacingOccurrences(of: "-", with: "−")
    }

    public static func degrees(_ value: Float) -> String {
        String(format: "%+.0f°", value).replacingOccurrences(of: "-", with: "−")
    }

    /// "12 min", "1 h 05 min".
    public static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(max(minutes, 0)) min" }
        return String(format: "%d h %02d min", minutes / 60, minutes % 60)
    }

    /// Compass-style description of an azimuth for VoiceOver and captions.
    public static func direction(azimuthDegrees: Float) -> String {
        let a = azimuthDegrees
        switch a {
        case -22.5..<22.5: return "ahead"
        case 22.5..<67.5: return "front right"
        case 67.5..<112.5: return "right"
        case 112.5..<157.5: return "behind right"
        case -67.5 ..< -22.5: return "front left"
        case -112.5 ..< -67.5: return "left"
        case -157.5 ..< -112.5: return "behind left"
        default: return "behind"
        }
    }
}

// MARK: - Preset helpers

public extension SoundscapePreset {
    /// Resolves a palette for any stored preset id (built-in or custom mix).
    static func palette(forPresetID id: String) -> SoundPalette {
        if let preset = preset(withID: id) { return preset.palette }
        return SoundPalette.obsidianVoid
    }

    /// Number of layers that currently produce sound.
    var activeLayerCount: Int { layers.filter { !$0.isMuted && $0.gain > 0.001 }.count }
}
