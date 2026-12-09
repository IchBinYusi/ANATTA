//
//  SpatialStageView.swift
//  AuraSonic
//
//  Interactive 3D perspective acoustic field. The listener sits at the
//  center of a foreshortened floor (Near / Mid / Horizon rings, meridians,
//  radiating wavefronts). Each layer floats above its floor position by its
//  elevation, casts a contact shadow, and is tethered to the listener by an
//  energy curve whose glow follows the layer's live level.
//
//  Drag a node to place it (SpatialCoordinate(stageX:stageY:) → moveLayer),
//  tap to select, double-tap to mute.
//

import SwiftUI
import simd

// MARK: - Projection

/// Maps normalized stage coordinates onto the tilted floor ellipse.
struct StageProjection {
    let size: CGSize

    /// Vertical foreshortening of the floor plane (cos of the camera tilt).
    static let foreshortening: CGFloat = 0.56
    /// Points of lift per unit of normalized elevation.
    static let liftPerElevation: CGFloat = 44

    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.54) }
    var radiusX: CGFloat {
        let byWidth = size.width / 2 - 34
        let byHeight = (size.height * 0.46 - 26) / Self.foreshortening
        return max(min(byWidth, byHeight), 40)
    }
    var radiusY: CGFloat { radiusX * Self.foreshortening }

    func ground(stageX: Float, stageY: Float) -> CGPoint {
        CGPoint(x: center.x + CGFloat(stageX) * radiusX, y: center.y + CGFloat(stageY) * radiusY)
    }

    func ground(_ c: SpatialCoordinate) -> CGPoint { ground(stageX: c.stageX, stageY: c.stageY) }

    func lift(_ c: SpatialCoordinate) -> CGFloat { CGFloat(c.elevation) * Self.liftPerElevation }

    /// Visual node center (floor point raised by elevation).
    func node(_ c: SpatialCoordinate) -> CGPoint {
        let g = ground(c)
        return CGPoint(x: g.x, y: g.y - lift(c))
    }

    /// Inverse projection of a floor point, clamped to the horizon ring.
    func stagePoint(fromGround p: CGPoint) -> SIMD2<Float> {
        var v = SIMD2(Float((p.x - center.x) / radiusX), Float((p.y - center.y) / radiusY))
        let len = simd_length(v)
        if len > 1 { v /= len }
        return v
    }
}

// MARK: - Stage

struct SpatialStageView: View {
    @Binding var selectedLayerID: SoundLayerConfig.ID?

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragAnchor: DragAnchor?

    private struct DragAnchor {
        var layerID: SoundLayerConfig.ID
        var ground: CGPoint
    }

    var body: some View {
        let preset = appState.selectedPreset
        GeometryReader { proxy in
            let projection = StageProjection(size: proxy.size)
            ZStack(alignment: .topLeading) {
                StageFieldCanvas(projection: projection, selectedLayerID: selectedLayerID)

                ForEach(preset.layers) { layer in
                    StageNodeView(layer: layer, isSelected: layer.id == selectedLayerID)
                        .gesture(dragGesture(for: layer, projection: projection))
                        .onTapGesture(count: 2) {
                            selectedLayerID = layer.id
                            appState.toggleMute(layer.id)
                        }
                        .onTapGesture {
                            withAnimation(AuraTheme.Motion.snappy) { selectedLayerID = layer.id }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(layer.name)
                        .accessibilityValue(Self.accessibilityValue(for: layer))
                        .accessibilityHint("Drag to place in 3D space. Double-tap to select.")
                        .accessibilityAddTraits(layer.id == selectedLayerID ? [.isSelected, .isButton] : .isButton)
                        .accessibilityAction { selectedLayerID = layer.id }
                        .accessibilityAction(named: "Move closer") { nudge(layer, distance: -0.1) }
                        .accessibilityAction(named: "Move farther") { nudge(layer, distance: 0.1) }
                        .accessibilityAction(named: "Rotate clockwise") { nudge(layer, degrees: 15) }
                        .accessibilityAction(named: "Rotate counterclockwise") { nudge(layer, degrees: -15) }
                        .accessibilityAction(named: layer.isMuted ? "Unmute" : "Mute") { appState.toggleMute(layer.id) }
                        .position(projection.node(layer.position))
                        .zIndex(Double(layer.position.stageY) + (layer.id == selectedLayerID ? 10 : 0))
                }

                ListenerGlyph()
                    .position(projection.center)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(.named(Self.space))
        }
        .overlay(alignment: .bottom) {
            if let selected = preset.layers.first(where: { $0.id == selectedLayerID }), selected.kind.isStereo {
                BinauralRoutingNote(tint: selected.color)
                    .padding(.horizontal, AuraTheme.Spacing.md)
                    .padding(.bottom, AuraTheme.Spacing.xs)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(AuraTheme.Motion.snappy, value: preset.layers.first(where: { $0.id == selectedLayerID })?.kind.isStereo ?? false)
    }

    private static let space = "spatial-stage"

    private func dragGesture(for layer: SoundLayerConfig, projection: StageProjection) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if dragAnchor?.layerID != layer.id {
                    dragAnchor = DragAnchor(layerID: layer.id, ground: projection.ground(layer.position))
                    selectedLayerID = layer.id
                }
                guard let anchor = dragAnchor else { return }
                let target = CGPoint(x: anchor.ground.x + value.translation.width, y: anchor.ground.y + value.translation.height)
                let p = projection.stagePoint(fromGround: target)
                let current = appState.selectedPreset.layers.first { $0.id == layer.id }?.position.elevation ?? layer.position.elevation
                appState.moveLayer(layer.id, to: SpatialCoordinate(stageX: p.x, stageY: p.y, elevation: current))
            }
            .onEnded { _ in
                dragAnchor = nil
                appState.endLayerDrag()
            }
    }

    private func nudge(_ layer: SoundLayerConfig, distance: Float = 0, degrees: Float = 0) {
        guard let live = appState.selectedPreset.layers.first(where: { $0.id == layer.id }) else { return }
        let p = live.position
        let moved = SpatialCoordinate(
            azimuth: p.azimuth + degrees * .pi / 180,
            elevation: p.elevation,
            distance: p.distance + distance
        )
        appState.moveLayer(layer.id, to: moved)
        appState.endLayerDrag()
    }

    static func accessibilityValue(for layer: SoundLayerConfig) -> String {
        let p = layer.position
        let meters = p.distance * SpatialCoordinate.stageRadiusMeters
        var parts = [
            AuraFormat.direction(azimuthDegrees: p.azimuthDegrees),
            String(format: "%.1f meters", meters),
            "gain \(AuraFormat.percent(Double(layer.gain)))",
        ]
        if p.elevation > 0.15 { parts.append("raised") } else if p.elevation < -0.15 { parts.append("lowered") }
        if layer.isMuted { parts.append("muted") }
        if layer.kind.isStereo { parts.append("stereo phase, bypasses HRTF") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Field canvas

private struct StageFieldCanvas: View {
    let projection: StageProjection
    let selectedLayerID: SoundLayerConfig.ID?

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var epoch = Date.now

    var body: some View {
        let animate = !reduceMotion && appState.isPlaying
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animate)) { context in
            let time = context.date.timeIntervalSince(epoch)
            let snapshot = FieldSnapshot(
                layers: appState.selectedPreset.layers,
                levels: appState.audioEngine.metrics.layerLevels,
                energy: appState.audioEngine.metrics.overallEnergy,
                accent: appState.selectedPreset.palette.accentColor,
                time: animate ? time : 0,
                selectedLayerID: selectedLayerID
            )
            let projection = self.projection
            Canvas { ctx, _ in
                StageFieldCanvas.draw(in: &ctx, projection: projection, snapshot: snapshot)
            }
        }
        .accessibilityHidden(true)
    }

    struct FieldSnapshot {
        var layers: [SoundLayerConfig]
        var levels: [SynthLayerKind: Float]
        var energy: Float
        var accent: Color
        var time: Double
        var selectedLayerID: SoundLayerConfig.ID?
    }

    static func draw(in ctx: inout GraphicsContext, projection pr: StageProjection, snapshot s: FieldSnapshot) {
        let c = pr.center
        func ellipse(_ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - pr.radiusX * r, y: c.y - pr.radiusY * r, width: pr.radiusX * r * 2, height: pr.radiusY * r * 2))
        }

        // Floor glow.
        ctx.fill(ellipse(1.08), with: .radialGradient(
            Gradient(colors: [s.accent.opacity(0.10), s.accent.opacity(0.03), .clear]),
            center: c, startRadius: 0, endRadius: pr.radiusX * 1.1))

        // Meridians every 30°.
        var meridians = Path()
        for i in 0..<12 {
            let a = Double(i) * .pi / 6
            let dir = CGPoint(x: sin(a), y: -cos(a))
            meridians.move(to: CGPoint(x: c.x + dir.x * pr.radiusX * 0.14, y: c.y + dir.y * pr.radiusY * 0.14))
            meridians.addLine(to: CGPoint(x: c.x + dir.x * pr.radiusX, y: c.y + dir.y * pr.radiusY))
        }
        ctx.stroke(meridians, with: .color(.white.opacity(0.06)), lineWidth: 0.75)

        // Distance rings — quarter steps match the haptic ring-crossing ticks
        // in `HapticsEngine.playLayerDragTick`. Back half dimmer for depth.
        let rings: [(CGFloat, String?)] = [(0.25, "Near"), (0.5, "Mid"), (0.75, nil), (1.0, "Horizon")]
        for (r, label) in rings {
            let path = ellipse(r)
            ctx.stroke(path, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.07), .white.opacity(r == 1 ? 0.30 : 0.18)]),
                startPoint: CGPoint(x: c.x, y: c.y - pr.radiusY * r), endPoint: CGPoint(x: c.x, y: c.y + pr.radiusY * r)),
                style: StrokeStyle(lineWidth: r == 1 ? 1.2 : 0.8, dash: r == 1 ? [] : [3, 5]))
            guard let label else { continue }
            let text = Text(label).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.42))
            ctx.draw(text, at: CGPoint(x: c.x + pr.radiusX * r * 0.72, y: c.y + pr.radiusY * r * 0.72 + 4), anchor: .topLeading)
        }
        // "Front" marker at the far edge.
        ctx.draw(Text("Front").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.5)),
                 at: CGPoint(x: c.x, y: c.y - pr.radiusY - 6), anchor: .bottom)

        // Radiating wavefronts from the listener.
        if s.time > 0 {
            for k in 0..<3 {
                let phase = (s.time * 0.22 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                let alpha = (1 - phase) * (0.10 + Double(s.energy) * 0.45)
                ctx.stroke(ellipse(CGFloat(0.12 + phase * 0.9)), with: .color(s.accent.opacity(alpha)), lineWidth: 1.2)
            }
        }

        // Contact shadows + elevation stems + tethers.
        for layer in s.layers {
            let ground = pr.ground(layer.position)
            let node = pr.node(layer.position)
            let scale = CGFloat(layer.position.perspectiveScale)
            let level = CGFloat(min((s.levels[layer.kind] ?? 0) * 4, 1))
            let color = layer.color
            let dim = layer.isMuted ? 0.25 : 1.0

            let shadowW = 34 * scale
            ctx.fill(Path(ellipseIn: CGRect(x: ground.x - shadowW / 2, y: ground.y - shadowW * 0.18, width: shadowW, height: shadowW * 0.36)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.35 * dim), .clear]), center: ground, startRadius: 0, endRadius: shadowW / 2))
            if abs(node.y - ground.y) > 2 {
                var stem = Path()
                stem.move(to: ground)
                stem.addLine(to: node)
                ctx.stroke(stem, with: .color(.white.opacity(0.14 * dim)), style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))
            }

            var tether = Path()
            tether.move(to: c)
            let mid = CGPoint(x: (c.x + node.x) / 2, y: (c.y + node.y) / 2 - 26 - abs(node.x - c.x) * 0.08)
            tether.addQuadCurve(to: node, control: mid)
            let selected = layer.id == s.selectedLayerID
            let strength = layer.isMuted ? 0.12 : 0.25 + Double(level) * 0.65
            let dash: [CGFloat] = layer.kind.isStereo || layer.isMuted ? [4, 4] : []
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 4))
                glow.stroke(tether, with: .color(color.opacity(strength * 0.8)), lineWidth: 3 + level * 4)
            }
            ctx.stroke(tether, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.08), color.opacity(strength)]),
                startPoint: c, endPoint: node),
                style: StrokeStyle(lineWidth: selected ? 2 : 1.2, lineCap: .round, dash: dash))
        }
    }
}

// MARK: - Node

private struct StageNodeView: View {
    let layer: SoundLayerConfig
    let isSelected: Bool

    @Environment(AppState.self) private var appState

    var body: some View {
        let scale = CGFloat(layer.position.perspectiveScale)
        let level = CGFloat(min((appState.audioEngine.metrics.layerLevels[layer.kind] ?? 0) * 4, 1))
        let pulse = layer.isMuted ? 1 : 1 + level * 0.18
        let diameter = 42 * scale
        let color = layer.color

        VStack(spacing: 3) {
            ZStack {
                // Outer energy halo.
                Circle()
                    .fill(RadialGradient(colors: [color.opacity(layer.isMuted ? 0 : 0.45 * Double(level) + 0.12), .clear],
                                         center: .center, startRadius: diameter * 0.3, endRadius: diameter))
                    .frame(width: diameter * 2, height: diameter * 2)
                // Shaded sphere.
                Circle()
                    .fill(RadialGradient(
                        colors: layer.isMuted
                            ? [Color(white: 0.55), Color(white: 0.25), Color(white: 0.08)]
                            : [.white.opacity(0.95), color, color.opacity(0.55), AuraTheme.Palette.obsidian],
                        center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: diameter * 0.8))
                    .frame(width: diameter, height: diameter)
                    .overlay(
                        Circle().strokeBorder(isSelected ? Color.white : color.opacity(0.6), lineWidth: isSelected ? 2 : 1)
                    )
                    .shadow(color: color.opacity(layer.isMuted ? 0 : 0.6), radius: 6 + level * 10)
                Image(systemName: layer.isMuted ? "speaker.slash.fill" : layer.symbolName)
                    .font(.system(size: max(diameter * 0.36, 12), weight: .semibold))
                    .foregroundStyle(AuraTheme.Palette.obsidian.opacity(0.85))
            }
            .frame(width: max(diameter, AuraTheme.Metrics.minTouchTarget), height: max(diameter, AuraTheme.Metrics.minTouchTarget))
            .scaleEffect(pulse)

            Text(layer.name)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(layer.isMuted ? 0.5 : 0.9))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(isSelected ? 0.55 : 0.3)))
                .lineLimit(1)
                .fixedSize()
        }
        .contentShape(Rectangle())
        .animation(AuraTheme.Motion.snappy, value: isSelected)
    }
}

private struct ListenerGlyph: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 38, height: 38)
                .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
            Image(systemName: "person.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
        }
        .accessibilityHidden(true)
    }
}

private struct BinauralRoutingNote: View {
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: AuraTheme.Spacing.xs) {
            Image(systemName: "headphones")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
            Text("Binaural Pulse plays in pure stereo phase and bypasses HRTF, so the beat forms accurately between your ears. Position sets its pan only.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, AuraTheme.Spacing.sm)
        .padding(.vertical, AuraTheme.Spacing.xs)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: AuraTheme.Radius.chip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AuraTheme.Radius.chip, style: .continuous).strokeBorder(tint.opacity(0.4), lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }
}
