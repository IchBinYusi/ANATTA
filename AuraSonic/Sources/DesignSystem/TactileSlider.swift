//
//  TactileSlider.swift
//  AuraSonic
//
//  Precision glass slider: 44-pt vertical hit region, luminous filled track,
//  specular pill thumb, live formatted readout, haptic detents at 0/50/100 %
//  and full VoiceOver adjustable support. Value is normalized `0...1`.
//

import SwiftUI

public struct TactileSlider: View {
    public var title: String
    @Binding public var value: Double
    public var tint: Color
    public var symbolName: String?
    public var step: Double
    public var isEnabled: Bool
    public var format: (Double) -> String
    public var onEditingChanged: (Bool) -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isDragging = false
    @State private var detentTick = 0

    private static let detents: [Double] = [0, 0.5, 1]
    private static let trackHeight: CGFloat = 6
    private static let thumbSize = CGSize(width: 30, height: 22)

    public init(
        _ title: String,
        value: Binding<Double>,
        tint: Color = AuraTheme.Palette.luminousCyan,
        symbolName: String? = nil,
        step: Double = 0.05,
        isEnabled: Bool = true,
        format: @escaping (Double) -> String = AuraFormat.percent,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.title = title
        self._value = value
        self.tint = tint
        self.symbolName = symbolName
        self.step = step
        self.isEnabled = isEnabled
        self.format = format
        self.onEditingChanged = onEditingChanged
    }

    public var body: some View {
        let ink = AuraTheme.Ink(contrast: contrast)
        VStack(alignment: .leading, spacing: AuraTheme.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: AuraTheme.Spacing.xs) {
                if let symbolName {
                    Image(systemName: symbolName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(width: 18)
                }
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ink.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: AuraTheme.Spacing.xs)
                Text(format(value))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isDragging ? tint : ink.secondary)
                    .contentTransition(.numericText(value: value))
            }
            track(ink: ink)
        }
        .opacity(isEnabled ? 1 : 0.4)
        .allowsHitTesting(isEnabled)
        .sensoryFeedback(.selection, trigger: detentTick)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
        .accessibilityHint(isEnabled ? "Swipe up or down to adjust." : "Unavailable for this layer.")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment: commit(value + step)
            case .decrement: commit(value - step)
            @unknown default: break
            }
        }
    }

    private func track(ink: AuraTheme.Ink) -> some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let thumbW = Self.thumbSize.width
            let usable = max(width - thumbW, 1)
            let clamped = min(max(value, 0), 1)
            let thumbX = usable * clamped
            ZStack(alignment: .leading) {
                // Recessed groove.
                Capsule()
                    .fill(ink.fill)
                    .overlay(Capsule().strokeBorder(ink.hairline, lineWidth: 0.5))
                    .frame(height: Self.trackHeight)
                // Detent marks.
                ForEach(Self.detents, id: \.self) { d in
                    Capsule()
                        .fill(ink.tertiary.opacity(0.6))
                        .frame(width: 2, height: 10)
                        .offset(x: thumbW / 2 + usable * d - 1)
                }
                // Luminous fill.
                Capsule()
                    .fill(
                        LinearGradient(colors: [tint.opacity(0.55), tint], startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: thumbX + thumbW / 2, height: Self.trackHeight)
                    .shadow(color: tint.opacity(isDragging ? 0.85 : 0.5), radius: isDragging ? 8 : 4)
                // Specular pill thumb.
                Capsule()
                    .fill(
                        LinearGradient(colors: [.white, Color(white: 0.82)], startPoint: .top, endPoint: .bottom)
                    )
                    .overlay(
                        Capsule()
                            .fill(LinearGradient(colors: [.white.opacity(0.9), .clear], startPoint: .top, endPoint: .center))
                            .padding(2)
                    )
                    .overlay(Capsule().strokeBorder(tint.opacity(0.6), lineWidth: 1))
                    .frame(width: thumbW, height: Self.thumbSize.height)
                    .scaleEffect(isDragging ? 1.12 : 1)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                    .shadow(color: tint.opacity(0.45), radius: isDragging ? 10 : 5)
                    .offset(x: thumbX)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        let raw = (gesture.location.x - thumbW / 2) / usable
                        commit(Double(raw))
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
            .animation(AuraTheme.Motion.snappy, value: isDragging)
        }
        .frame(height: AuraTheme.Metrics.minTouchTarget)
    }

    private func commit(_ newValue: Double) {
        let clamped = min(max(newValue, 0), 1)
        let old = min(max(value, 0), 1)
        // Tick when the thumb reaches or crosses 0 %, 50 % or 100 % — crossing
        // detection means a fast drag can never skip a detent.
        let crossed = old != clamped && Self.detents.contains { d in
            old != d && min(old, clamped) <= d && d <= max(old, clamped)
        }
        if crossed { detentTick &+= 1 }
        value = clamped
    }
}

#Preview {
    @Previewable @State var value = 0.42
    TactileSlider("Gain", value: $value, tint: .cyan, symbolName: "speaker.wave.2")
        .padding()
        .background(Color.black)
}
