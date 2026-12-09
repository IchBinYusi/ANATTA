//
//  AtlasView.swift
//  AuraSonic
//
//  Listening insights computed from real `ListeningSession` rows. Nothing is
//  pre-filled: a fresh install shows an honest empty state. Portfolio
//  reviewers can add clearly-labeled sample sessions from the toolbar menu;
//  those rows carry a recognizable id prefix and display a "Sample" tag.
//

import Charts
import SwiftData
import SwiftUI

struct AtlasView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ListeningSession.startedAt, order: .reverse) private var sessions: [ListeningSession]

    @State private var isClearConfirmationPresented = false

    var body: some View {
        NavigationStack {
            List {
                if sessions.isEmpty {
                    Section {
                        AtlasEmptyState(
                            onStart: {
                                appState.selectedTab = .sanctuary
                                appState.startPlayback()
                            },
                            onLoadSamples: seedSampleSessions
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        AtlasSummaryPanel(stats: AtlasStats(sessions: sessions))
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                            .listRowBackground(Color.clear)
                    }

                    Section {
                        ImmersionByWorldChart(sessions: sessions)
                            .padding(.vertical, AuraTheme.Spacing.xs)
                            .listRowBackground(Color.white.opacity(0.05))
                    } header: {
                        AtlasHeader(title: "Immersion by World", detail: "Minutes")
                    }

                    Section {
                        AcousticEnergyChart(sessions: Array(sessions.prefix(24)))
                            .padding(.vertical, AuraTheme.Spacing.xs)
                            .listRowBackground(Color.white.opacity(0.05))
                    } header: {
                        AtlasHeader(title: "Acoustic Energy", detail: "Recent sessions")
                    }
                }

                Section {
                    InspectorEntryCard {
                        appState.isInspectorPresented = true
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                if !sessions.isEmpty {
                    Section {
                        ForEach(sessions.prefix(50)) { session in
                            SessionRow(session: session)
                                .listRowBackground(Color.white.opacity(0.05))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        delete(session)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        AtlasHeader(title: "Recent Sessions", detail: "\(sessions.count) total")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background {
                NebulaBackgroundView(reactivity: 0.3, isActive: appState.selectedTab == .atlas)
                    .ignoresSafeArea()
            }
            .navigationTitle("Atlas")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Add Sample Sessions (Demo Data)", systemImage: "wand.and.stars", action: seedSampleSessions)
                        Button("Clear History", systemImage: "trash", role: .destructive) {
                            isClearConfirmationPresented = true
                        }
                        .disabled(sessions.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(minWidth: AuraTheme.Metrics.minTouchTarget, minHeight: AuraTheme.Metrics.minTouchTarget)
                    }
                    .accessibilityLabel("History options")
                }
            }
            .confirmationDialog(
                "Clear all listening history?",
                isPresented: $isClearConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("Clear \(sessions.count) Sessions", role: .destructive, action: clearHistory)
            } message: {
                Text("This removes every session, including sample data. Saved mixes are kept.")
            }
        }
    }

    // MARK: Data actions

    private func delete(_ session: ListeningSession) {
        withAnimation {
            modelContext.delete(session)
            try? modelContext.save()
        }
    }

    private func clearHistory() {
        withAnimation {
            for session in sessions { modelContext.delete(session) }
            try? modelContext.save()
        }
    }

    private func seedSampleSessions() {
        withAnimation {
            for summary in AtlasSampleData.makeSessions(now: .now) {
                modelContext.insert(ListeningSession(summary: summary))
            }
            try? modelContext.save()
        }
    }
}

// MARK: - Sample data (explicitly labeled)

enum AtlasSampleData {
    /// Sample rows use this UUID prefix so the UI can tag them honestly.
    static let idPrefix = "5A3B1E00-"

    static func isSample(_ id: UUID) -> Bool { id.uuidString.hasPrefix(idPrefix) }

    static func makeID(index: Int) -> UUID {
        let tail = UUID().uuidString.suffix(27) // keep the canonical 8-4-4-4-12 shape
        return UUID(uuidString: idPrefix + tail) ?? UUID()
    }

    /// 18 deterministic-looking sessions spread over the last two weeks.
    static func makeSessions(now: Date) -> [ListeningSessionSummary] {
        let catalog = SoundscapePreset.catalog
        var rng = SystemRandomNumberGenerator()
        return (0..<18).map { i in
            let preset = catalog[(i * 7 + i / 3) % catalog.count]
            let daysAgo = Double(i) * 0.8 + Double.random(in: 0...0.4, using: &rng)
            let start = now.addingTimeInterval(-daysAgo * 86_400 - Double.random(in: 1_800...14_400, using: &rng))
            let minutes = Double.random(in: 6...48, using: &rng)
            return ListeningSessionSummary(
                id: makeID(index: i),
                presetId: preset.id,
                presetTitle: preset.title,
                startedAt: start,
                durationSeconds: minutes * 60,
                averageEnergy: Float.random(in: 0.18...0.62, using: &rng),
                peakDecibels: Float.random(in: -28 ... -11, using: &rng)
            )
        }
    }
}

// MARK: - Stats

struct AtlasStats {
    var totalSessions: Int
    var totalMinutes: Double
    var peakDecibels: Float
    var favoriteTitle: String?
    var favoritePresetID: String?
    var averageEnergy: Float
    var sampleCount: Int

    init(sessions: [ListeningSession]) {
        totalSessions = sessions.count
        totalMinutes = sessions.reduce(0) { $0 + $1.durationMinutes }
        peakDecibels = sessions.map(\.peakDecibels).max() ?? -120
        averageEnergy = sessions.isEmpty ? 0 : sessions.reduce(Float(0)) { $0 + $1.averageEnergy } / Float(sessions.count)
        sampleCount = sessions.filter { AtlasSampleData.isSample($0.id) }.count
        var byPreset: [String: (title: String, minutes: Double)] = [:]
        for s in sessions {
            byPreset[s.presetId, default: (s.presetTitle, 0)].minutes += s.durationMinutes
        }
        let favorite = byPreset.max { $0.value.minutes < $1.value.minutes }
        favoriteTitle = favorite?.value.title
        favoritePresetID = favorite?.key
    }
}

// MARK: - Summary

private struct AtlasSummaryPanel: View {
    let stats: AtlasStats

    var body: some View {
        let palette = SoundscapePreset.palette(forPresetID: stats.favoritePresetID ?? "")
        VStack(alignment: .leading, spacing: AuraTheme.Spacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: AuraTheme.Spacing.xs) {
                Text(stats.totalMinutes, format: .number.precision(.fractionLength(0)))
                    .font(.auraMetricLarge)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text("minutes immersed")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .accessibilityElement(children: .combine)

            if let favorite = stats.favoriteTitle {
                HStack(spacing: AuraTheme.Spacing.sm) {
                    PaletteOrb(palette: palette, size: 30, isGlowing: true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Most visited")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                        Text(favorite)
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            Divider().overlay(Color.white.opacity(0.12))

            HStack(spacing: 0) {
                InlineStat(value: "\(stats.totalSessions)", label: "Sessions")
                InlineStat(value: AuraFormat.decibels(stats.peakDecibels), label: "Peak level")
                InlineStat(value: AuraFormat.percent(Double(stats.averageEnergy)), label: "Avg energy")
            }

            if stats.sampleCount > 0 {
                Label("\(stats.sampleCount) of these sessions are sample data added from the menu.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(AuraTheme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .spatialGlassCard(tint: palette.primaryColor, cornerRadius: AuraTheme.Radius.panel, intensity: 0.6)
    }
}

private struct InlineStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.auraMetric)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct AtlasHeader: View {
    let title: String
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline).foregroundStyle(.white)
            Spacer()
            if let detail { Text(detail).font(.footnote).foregroundStyle(.white.opacity(0.55)) }
        }
        .textCase(nil)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Charts

private struct ImmersionByWorldChart: View {
    let sessions: [ListeningSession]

    private struct Entry: Identifiable {
        var id: String
        var title: String
        var minutes: Double
        var palette: SoundPalette
    }

    var body: some View {
        let entries = Self.entries(from: sessions)
        Chart(entries) { entry in
            BarMark(
                x: .value("Minutes", entry.minutes),
                y: .value("World", entry.title)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [entry.palette.secondaryColor, entry.palette.primaryColor, entry.palette.accentColor],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .cornerRadius(6)
            .annotation(position: .trailing, alignment: .leading) {
                Text(entry.minutes, format: .number.precision(.fractionLength(0)))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
            }
            .accessibilityLabel(entry.title)
            .accessibilityValue("\(Int(entry.minutes.rounded())) minutes")
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
                AxisValueLabel().foregroundStyle(.white.opacity(0.55))
            }
        }
        .chartYAxis {
            AxisMarks { _ in
                AxisValueLabel().foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(height: max(CGFloat(entries.count) * 40, 120))
    }

    private static func entries(from sessions: [ListeningSession]) -> [Entry] {
        var totals: [String: Entry] = [:]
        for s in sessions {
            totals[s.presetId, default: Entry(id: s.presetId, title: s.presetTitle, minutes: 0,
                                              palette: SoundscapePreset.palette(forPresetID: s.presetId))].minutes += s.durationMinutes
        }
        return totals.values.sorted { $0.minutes > $1.minutes }
    }
}

private struct AcousticEnergyChart: View {
    let sessions: [ListeningSession]

    var body: some View {
        let ordered = sessions.sorted { $0.startedAt < $1.startedAt }
        let accent = AuraTheme.Palette.luminousCyan
        Chart(ordered) { session in
            AreaMark(
                x: .value("Date", session.startedAt),
                y: .value("Energy", Double(session.averageEnergy) * 100)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(
                LinearGradient(colors: [accent.opacity(0.55), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom)
            )
            LineMark(
                x: .value("Date", session.startedAt),
                y: .value("Energy", Double(session.averageEnergy) * 100)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(accent)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            PointMark(
                x: .value("Date", session.startedAt),
                y: .value("Energy", Double(session.averageEnergy) * 100)
            )
            .symbolSize(28)
            .foregroundStyle(SoundscapePreset.palette(forPresetID: session.presetId).accentColor)
            .accessibilityLabel("\(session.presetTitle), \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
            .accessibilityValue("Average energy \(Int((session.averageEnergy * 100).rounded())) percent")
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
                AxisValueLabel {
                    if let v = value.as(Int.self) { Text("\(v)%") }
                }
                .foregroundStyle(.white.opacity(0.55))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(height: 180)
    }
}

// MARK: - Inspector entry

private struct InspectorEntryCard: View {
    let action: () -> Void
    @Environment(AppState.self) private var appState

    var body: some View {
        let telemetry = appState.telemetry
        Button(action: action) {
            HStack(spacing: AuraTheme.Spacing.md) {
                Image(systemName: "waveform.path.ecg.rectangle")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AuraTheme.Palette.luminousCyan)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live Engine & Metal Telemetry")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    Text(telemetry.isMetalActive
                         ? "\(Int(telemetry.fps.rounded())) fps · \(String(format: "%.1f", telemetry.gpuFrameTimeMs)) ms GPU · FFT · CoreMotion · Haptics"
                         : "GPU, FFT, CoreMotion and CoreHaptics diagnostics")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(AuraTheme.Spacing.md)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .spatialGlassCard(tint: AuraTheme.Palette.luminousCyan, cornerRadius: AuraTheme.Radius.card, intensity: 0.7)
        .accessibilityHint("Opens the live telemetry inspector.")
    }
}

// MARK: - Session row

private struct SessionRow: View {
    let session: ListeningSession

    var body: some View {
        let palette = SoundscapePreset.palette(forPresetID: session.presetId)
        let isSample = AtlasSampleData.isSample(session.id)
        HStack(spacing: AuraTheme.Spacing.sm) {
            PaletteOrb(palette: palette, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(session.presetTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if isSample {
                        Text("Sample")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.75))
                    }
                }
                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: AuraTheme.Spacing.xs)
            VStack(alignment: .trailing, spacing: 2) {
                Text(AuraFormat.duration(session.durationSeconds))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(AuraFormat.decibels(session.peakDecibels) + " peak")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Swipe left to delete.")
    }
}

// MARK: - Empty state

private struct AtlasEmptyState: View {
    let onStart: () -> Void
    let onLoadSamples: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No listening sessions yet", systemImage: "chart.xyaxis.line")
        } description: {
            Text("Sessions longer than 30 seconds are recorded here with real duration, energy and peak level.")
        } actions: {
            Button(action: onStart) {
                Text("Start Listening")
                    .fontWeight(.semibold)
                    .frame(minHeight: AuraTheme.Metrics.minTouchTarget)
            }
            .buttonStyle(.borderedProminent)

            Button(action: onLoadSamples) {
                Text("Load Demo Sessions")
                    .font(.footnote)
                    .frame(minHeight: AuraTheme.Metrics.minTouchTarget)
            }
            .buttonStyle(.borderless)
            .tint(.white.opacity(0.7))
            .accessibilityHint("Adds clearly labeled sample sessions so the charts can be previewed.")
        }
        .foregroundStyle(.white)
    }
}

#Preview {
    AtlasView()
        .environment(AppState())
        .modelContainer(for: AuraSonicSchema.models, inMemory: true)
        .preferredColorScheme(.dark)
}
