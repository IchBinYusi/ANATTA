//
//  PaletteOrb.swift
//  AuraSonic
//
//  Small shaded sphere preview of a `SoundPalette`, used for preset chips,
//  saved-mix rows and session rows. Pure SwiftUI (no GPU pipeline needed).
//

import SwiftUI

public struct PaletteOrb: View {
    public var palette: SoundPalette
    public var size: CGFloat
    public var isGlowing: Bool

    public init(palette: SoundPalette, size: CGFloat = 28, isGlowing: Bool = false) {
        self.palette = palette
        self.size = size
        self.isGlowing = isGlowing
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [palette.accentColor, palette.primaryColor, palette.secondaryColor, palette.backgroundBottomColor],
                        center: UnitPoint(x: 0.34, y: 0.3),
                        startRadius: 0,
                        endRadius: size * 0.75
                    )
                )
            // Specular highlight.
            Ellipse()
                .fill(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.5, height: size * 0.3)
                .offset(x: -size * 0.1, y: -size * 0.22)
                .blur(radius: size * 0.03)
            Circle()
                .strokeBorder(palette.glowColor.opacity(0.55), lineWidth: max(size * 0.03, 0.75))
        }
        .frame(width: size, height: size)
        .shadow(color: palette.glowColor.opacity(isGlowing ? 0.8 : 0.35), radius: isGlowing ? size * 0.35 : size * 0.15)
        .accessibilityHidden(true)
    }
}
