//
//  RootView.swift
//  AuraSonic
//
//  Native iOS 18 tab structure, global sheets, lifecycle wiring and the
//  bridge that persists completed listening sessions into SwiftData.
//

import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var appState = appState

        TabView(selection: $appState.selectedTab) {
            Tab(AppTab.sanctuary.title, systemImage: AppTab.sanctuary.symbolName, value: AppTab.sanctuary) {
                SanctuaryView()
            }
            Tab(AppTab.mixer.title, systemImage: AppTab.mixer.symbolName, value: AppTab.mixer) {
                SpatialMixerView()
            }
            Tab(AppTab.library.title, systemImage: AppTab.library.symbolName, value: AppTab.library) {
                LibraryView()
            }
            Tab(AppTab.atlas.title, systemImage: AppTab.atlas.symbolName, value: AppTab.atlas) {
                AtlasView()
            }
        }
        .sheet(isPresented: $appState.isInspectorPresented) {
            TelemetryInspectorSheet()
        }
        .sheet(isPresented: $appState.isMixSaveSheetPresented) {
            SaveMixSheet()
        }
        .task {
            let context = modelContext
            appState.onSessionCompleted = { summary in
                context.insert(ListeningSession(summary: summary))
                try? context.save()
            }
            appState.bootstrap()
        }
        .onChange(of: scenePhase) { _, phase in
            appState.handleScenePhase(phase)
        }
    }
}

#Preview {
    RootView()
        .environment(AppState())
        .modelContainer(for: AuraSonicSchema.models, inMemory: true)
        .preferredColorScheme(.dark)
}
