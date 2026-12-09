//
//  AuraSonicApp.swift
//  AuraSonic
//
//  App entry point: owns the main-actor `AppState` and the SwiftData
//  container (persistent store, falling back to an in-memory store so the app
//  still launches if the on-disk store cannot be opened).
//

import SwiftData
import SwiftUI
import os

@main
struct AuraSonicApp: App {
    @State private var appState = AppState()
    private let modelContainer: ModelContainer = AuraSonicApp.makeModelContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .preferredColorScheme(.dark)
                .tint(AuraTheme.Palette.luminousCyan)
        }
        .modelContainer(modelContainer)
    }

    /// Persistent store first; in-memory fallback keeps the app usable (mixes
    /// and history simply won't survive relaunch) instead of crashing.
    nonisolated static func makeModelContainer() -> ModelContainer {
        let log = Logger(subsystem: "AuraSonic", category: "Persistence")
        let schema = Schema(AuraSonicSchema.models)
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)])
        } catch {
            log.error("Persistent store unavailable, using in-memory store: \(error.localizedDescription, privacy: .public)")
        }
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        } catch {
            fatalError("Unable to create even an in-memory ModelContainer: \(error)")
        }
    }
}
