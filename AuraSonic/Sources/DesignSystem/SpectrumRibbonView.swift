//
//  SpectrumRibbonView.swift
//  AuraSonic
//
//  Canvas renderer for the 32-band mel spectrum: a receding "depth echo"
//  ribbon, a luminous filled wave, glowing front bars with floating peak caps
//  and a fading mirror reflection. `SpectrumRibbonView` is pure (pass values);
//  `LiveSpectrumRibbon` reads the engine so only it redraws at meter rate.
//

import SwiftUI

public struct SpectrumRibbonView: View {
    public var spectrum: [Float]
    public var palette: SoundPalette
    public var showsReflection: Bool
    public var showsGlow: Bool

    public init(spectrum: [Float], palette: SoundPalette, showsReflection: Bool = true, showsGlow: Bool = true) {
        self.spectrum = spectrum
        self.palette = palette
        self.showsReflection = showsReflection
        self.showsGlow = showsGlow
    }

    public var body: some View {
        let values = spectrum.isEmpty ? Array(repeating: Float(0), count: AudioMetrics.bandCount) : spectrum
        let primary = palette.primaryColor
        let secondary = palette.secondaryColor
        let accent = palette.accentColor
        let reflection = showsReflection
        let glow = showsGlow

        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            Self.draw(
                in: &ctx, size: size, values: values,
                primary: primary, secondary: secondary, accent: accent,
                reflection: reflection, glow: glow
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Live frequency spectrum")
        .accessibilityValue(Self.accessibilitySummary(values))
    }

    // MARK: Drawing

    private static func draw(
        in ctx: inout GraphicsContext, size: CGSize, values: [Float],
        primary: Color, secondary: Color, accent: Color,
        reflection: Bool, glow: Bool
    ) {
        let count = values.count
        guard count > 1, size.width > 4, size.height > 4 else { return }
        let baseline = reflection ? size.height * 0.74 : size.height - 1
        let maxHeight = max(baseline - 6, 1)
        let step = size.width / CGFloat(count)
        let heights = values.map { CGFloat(min(max($0, 0), 1)) * maxHeight }

        func points(scale: CGFloat, dx: CGFloat, dy: CGFloat) -> [CGPoint] {
            heights.enumerated().map { i, h in
                CGPoint(x: (CGFloat(i) + 0.5) * step + dx, y: baseline - max(h * scale, 1.5) + dy)
            }
        }

        // 1) Depth echo — a softer ribbon receding up/right for a layered 3D read.
        let back = smoothPath(points(scale: 0.86, dx: step * 0.6, dy: -7), baseline: baseline - 7, closed: true, width: size.width)
        ctx.fill(back, with: .linearGradient(
            Gradient(colors: [secondary.opacity(0.28), secondary.opacity(0.02)]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: baseline)))

        // 2) Luminous wave body.
        let front = points(scale: 1, dx: 0, dy: 0)
        let body = smoothPath(front, baseline: baseline, closed: true, width: size.width)
        ctx.fill(body, with: .linearGradient(
            Gradient(colors: [primary.opacity(0.34), primary.opacity(0.04)]),
            startPoint: CGPoint(x: 0, y: baseline - maxHeight), endPoint: CGPoint(x: 0, y: baseline)))
        ctx.stroke(smoothPath(front, baseline: baseline, closed: false, width: size.width),
                   with: .color(accent.opacity(0.75)), lineWidth: 1.2)

        // 3) Front bars with glow and floating caps.
        let barWidth = max(step * 0.5, 1.5)
        var bars = Path()
        var caps = Path()
        for (i, h) in heights.enumerated() {
            let x = (CGFloat(i) + 0.5) * step - barWidth / 2
            let barH = max(h, 2)
            bars.addRoundedRect(in: CGRect(x: x, y: baseline - barH, width: barWidth, height: barH),
                                cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
            if h > 3 {
                caps.addRoundedRect(in: CGRect(x: x - 0.5, y: baseline - barH - 5, width: barWidth + 1, height: 2),
                                    cornerSize: CGSize(width: 1, height: 1))
            }
        }
        let barShading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [accent, primary, secondary.opacity(0.7)]),
            startPoint: CGPoint(x: 0, y: baseline - maxHeight), endPoint: CGPoint(x: 0, y: baseline))
        if glow {
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 6))
                layer.opacity = 0.7
                layer.fill(bars, with: .color(primary))
            }
        }
        ctx.fill(bars, with: barShading)
        ctx.fill(caps, with: .color(.white.opacity(0.85)))

        // 4) Mirror reflection fading into the floor.
        if reflection {
            ctx.drawLayer { layer in
                layer.translateBy(x: 0, y: baseline * 2 + 2)
                layer.scaleBy(x: 1, y: -1)
                layer.opacity = 0.22
                layer.fill(bars, with: .linearGradient(
                    Gradient(colors: [primary.opacity(0), primary]),
                    startPoint: CGPoint(x: 0, y: baseline - maxHeight * 0.6), endPoint: CGPoint(x: 0, y: baseline)))
            }
            ctx.fill(Path(CGRect(x: 0, y: baseline, width: size.width, height: 0.75)),
                     with: .color(.white.opacity(0.14)))
        }
    }

    /// Catmull-Rom → cubic Bézier through the band tops.
    private static func smoothPath(_ pts: [CGPoint], baseline: CGFloat, closed: Bool, width: CGFloat) -> Path {
        var path = Path()
        guard let first = pts.first, let last = pts.last else { return path }
        if closed {
            path.move(to: CGPoint(x: 0, y: baseline))
            path.addLine(to: CGPoint(x: 0, y: first.y))
            path.addLine(to: first)
        } else {
            path.move(to: first)
        }
        for i in 0..<(pts.count - 1) {
            let p0 = pts[max(i - 1, 0)]
            let p1 = pts[i]
            let p2 = pts[i + 1]
            let p3 = pts[min(i + 2, pts.count - 1)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        if closed {
            path.addLine(to: CGPoint(x: width, y: last.y))
            path.addLine(to: CGPoint(x: width, y: baseline))
            path.closeSubpath()
        }
        return path
    }

    static func accessibilitySummary(_ values: [Float]) -> String {
        guard !values.isEmpty else { return "Silent" }
        let third = max(values.count / 3, 1)
        func level(_ slice: ArraySlice<Float>) -> String {
            let mean = slice.reduce(0, +) / Float(max(slice.count, 1))
            switch mean {
            case ..<0.05: return "quiet"
            case ..<0.35: return "soft"
            case ..<0.65: return "moderate"
            default: return "strong"
            }
        }
        let lows = level(values.prefix(third))
        let mids = level(values.dropFirst(third).prefix(third))
        let highs = level(values.suffix(values.count - 2 * third))
        return "Lows \(lows), mids \(mids), highs \(highs)"
    }
}

/// Spectrum bound to the live engine metrics and the active palette.
public struct LiveSpectrumRibbon: View {
    public var showsReflection: Bool
    public var palette: SoundPalette?

    @Environment(AppState.self) private var appState: AppState?

    public init(showsReflection: Bool = true, palette: SoundPalette? = nil) {
        self.showsReflection = showsReflection
        self.palette = palette
    }

    public var body: some View {
        SpectrumRibbonView(
            spectrum: appState?.audioEngine.metrics.spectrum ?? AudioMetrics.silent.spectrum,
            palette: palette ?? appState?.selectedPreset.palette ?? .obsidianVoid,
            showsReflection: showsReflection
        )
    }
}

#Preview {
    SpectrumRibbonView(
        spectrum: (0..<32).map { i in Float(0.5 + 0.45 * sin(Double(i) / 4)) },
        palette: SoundscapePreset.obsidianTide.palette
    )
    .frame(height: 90)
    .padding()
    .background(Color.black)
}
