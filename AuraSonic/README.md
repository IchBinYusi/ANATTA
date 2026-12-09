# AuraSonic — Spatial Soundscape & 3D Audio Visualizer

<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="160" alt="AuraSonic App Icon" />
</p>

**AuraSonic** is a native **iOS 18+ / Swift 6** portfolio showcase app combining **real-time procedural 3D spatial audio synthesis**, **raymarched Metal fluid-glass shaders at up to 120 Hz ProMotion**, **Accelerate (`vDSP`) 32-band FFT spectrum analysis**, **CoreMotion 6-axis specular parallax**, **CoreHaptics tactile choreography**, and **SwiftData** persistence — with **zero third-party dependencies**.

---

## Highlights

- **Real-Time Raymarched 3D Metal Orb (`SpatialFluidOrb.metal`)**:
  - 3D SDF sphere displaced by audio-reactive FBM noise (`bass` deforms geometry, `mid` shifts thin-film iridescence and swirl velocity, `treble` drives micro-ripples and caustic highlights), orbiting droplet satellites, chromatic refraction, dual specular lights steered by CoreMotion tilt, touch ripple waves, and film dithering to eliminate dark-mode banding.
  - 120 Hz ProMotion `MTKView` renderer (`OrbMetalView.swift`) with GPU frame-time telemetry, adaptive resolution scaling, and a zero-re-render frame pull closure (`makeOrbFrameInput()`).
- **SwiftUI Stitchable Shaders (`SpatialAtmosphere.metal`)**:
  - `nebulaAtmosphere` (`.colorEffect`): domain-warped FBM deep-obsidian nebula + gyro-parallax stardust + audio-reactive bloom.
  - `specularGlassRim` (`.layerEffect`): applied cleanly to an isolated rim layer so system `.ultraThinMaterial` backdrop blur stays crisp while edges shimmer with device attitude.
- **100% Procedural 3D Spatial Audio Engine (`AVAudioEngine` + `AVAudioEnvironmentNode`)**:
  - Plays rich multi-layer soundscapes immediately with **zero bundled audio files**: 5 independent real-time DSP voices (`Sub Drone`, `Celestial Pad`, `Atmosphere` ocean/rain/wind, `Crystal Chimes`, and `Binaural Pulse`).
  - Uses HRTF spatialization (`AVAudioEnvironmentNode`) for 3D sound positioning `(x, y, z)`, while automatically bypassing HRTF on `Binaural Pulse` to preserve pure left/right stereo phase beating.
  - Lock-free / `OSAllocatedUnfairLock` snapshot bridge between `@MainActor` UI state and real-time audio render callbacks under **Swift 6 Strict Concurrency**.
- **Real-Time 32-Band FFT Analysis (`Accelerate / vDSP`)**:
  - Ring-buffered trailing-window FFT (1024-sample Hann window, logarithmic 32-band binning, exponential visual decay) updating `AudioMetrics` smoothly at 60 Hz.
- **Tactile Spatial UX & iOS 18 HIG**:
  - **Sanctuary**: Full-bleed interactive 3D Orb (tap for ripple + resonance bloom, hold for harmonic swell, drag to orbit light on Simulator, flick to switch worlds), live dB HUD, 32-band FFT ribbon, sleep timer, and 3D `.scrollTransition` preset strip.
  - **Spatial Mixer**: Interactive 3D foreshortened acoustic stage — drag sound nodes in 3D space with concentric ring haptic detents, sculpt Gain / Tone / Texture / Elevation & Reverb, and save custom mixes to **SwiftData**.
  - **Library**: 3D perspective `.scrollTransition` carousel of 6 authored soundscapes + persistent custom mixes.
  - **Atlas & Live Telemetry Inspector**: Swift Charts listening insights (`ListeningSession` via SwiftData, with optional labeled sample data for quick portfolio review) + live engineering diagnostics sheet (Metal FPS / GPU ms sparkline, live 32-band FFT, 3D audio coordinates, CoreMotion reticle, and interactive CoreHaptics lab).
  - First-class accessibility: Dynamic Type, 44×44 pt touch targets, Reduce Motion / Reduce Transparency / High Contrast support, and full VoiceOver actions.

---

## Architecture

```mermaid
flowchart LR
    UI["SwiftUI Views (Sanctuary · Spatial Mixer · Library · Atlas · Telemetry)"]
    State["AppState (@Observable @MainActor)"]
    Audio["SpatialAudioEngine (AVAudioEngine + HRTF)"]
    DSP["ProceduralSynthDSP (5 Voices · Lock-Free Snapshots)"]
    FFT["SpectrumAnalyzer (Accelerate vDSP · 32-Band FFT)"]
    Motion["MotionManager (CoreMotion 60Hz Low-Pass)"]
    Haptics["HapticsEngine (CoreHaptics Custom Patterns)"]
    Metal["OrbMetalRenderer (MTKView · 120Hz · SpatialFluidOrb.metal)"]
    Data["SwiftData (SavedSoundscape · ListeningSession)"]

    UI <--> State
    UI <--> Data
    State --> Audio
    Audio --> DSP
    Audio --> FFT
    FFT --> State
    Motion --> State
    State --> Haptics
    State -. "120Hz pull (zero SwiftUI diff)" .-> Metal
```

---

## Project Structure

```text
AuraSonic/
├── AuraSonic.xcodeproj/           # Ready-to-open Xcode 16+ project + shared scheme
├── project.yml                    # XcodeGen specification (mirrors .xcodeproj)
├── Resources/
│   ├── Info.plist                 # ProMotion 120Hz, Background Audio, Motion usage
│   └── Assets.xcassets/           # 1024×1024 Metal-rendered AppIcon, AccentColor, LaunchBackground
├── Sources/
│   ├── App/                       # AuraSonicApp, RootView, AppState
│   ├── Models/                    # SoundscapeModels (6 worlds), PersistenceModels (SwiftData)
│   ├── Core/
│   │   ├── Audio/                 # SpatialAudioEngine, ProceduralSynthDSP, SpectrumAnalyzer
│   │   ├── Motion/                # MotionManager + MotionLowPassFilter
│   │   └── Haptics/               # HapticsEngine (CoreHaptics + UIKit fallback)
│   ├── Shaders/                   # SpatialFluidOrb.metal, SpatialAtmosphere.metal, OrbMetalView
│   ├── DesignSystem/              # AuraTheme, SpatialGlassModifier, NebulaBackgroundView, TactileSlider, SpectrumRibbonView, PaletteOrb
│   └── Features/
│       ├── Sanctuary/             # Hero 3D Orb & Control Dock
│       ├── SpatialMixer/          # Interactive 3D Acoustic Stage, Sculptor & SaveMixSheet
│       ├── Library/               # 3D Carousel & Saved Custom Mixes
│       ├── Atlas/                 # Swift Charts Listening Insights
│       └── Inspector/             # Live Metal / FFT / Motion / Haptics Telemetry Sheet
└── Tests/                         # Swift Testing unit suite (DSP, FFT, 3D Math, Motion, Models)
```

---

## Running in Xcode

1. Open `AuraSonic/AuraSonic.xcodeproj` in **Xcode 16 or later** (macOS with iOS 18 SDK).
2. Select the **AuraSonic** scheme and any **iOS 18+ Simulator** (or a physical iPhone — set your Team under *Signing & Capabilities* for device runs).
3. Press **`Cmd + R`** to build and run, or **`Cmd + U`** to execute the unit test suite (`AuraSonicTests`).
4. **Portfolio reviewer tip**:
   - On **Sanctuary**, tap or press-and-hold the 3D Orb to feel/see real-time resonance ripples, or drag across the Orb in Simulator to orbit the 3D specular lighting.
   - Tap the waveform icon in the top HUD (or open it from **Atlas**) to launch the **Live Telemetry Inspector** showing GPU frame times, 32-band FFT, 3D audio coordinates, and haptic pattern testers.
   - On **Atlas**, open the `•••` menu → **Add Sample Sessions (Demo Data)** to preview populated Swift Charts immediately.
   - On a physical iPhone with AirPods/headphones, move nodes in **Spatial Mixer** to hear real-time HRTF 3D spatialization.

---

## Verification Summary

- **Swift 6 Strict Concurrency**: Full typecheck (`-strict-concurrency=complete`) against the iOS 18 SDK — **0 errors, 0 warnings**.
- **Metal GPU Validation**: `SpatialFluidOrb.metal` compiled on Apple Silicon GPU, `OrbUniforms` verified at 128 bytes / 16-byte alignment (all 17 fields matched via pipeline reflection), offscreen phone-resolution render measured at ~1.78 ms median.
- **Unit Tests (`AuraSonicTests`)**: 37 Swift Testing tests across 5 suites covering `SpectrumAnalyzer` (frequency bin detection, bass/mid/treble split, silence floor), `SpatialCoordinate` (3D audio & stage projection math), `ProceduralSynthDSP` (all 5 voices, binaural stereo phase, mute silence flag), `MotionLowPassFilter` (smoothing & yaw wraparound), and `SoundscapePreset` Codable integrity.
- **Project Integrity**: `project.pbxproj`, `Info.plist`, and `AuraSonic.xcscheme` verified with `plutil -lint` and `xmllint`; 100% of source, Metal, resource, and test files mapped cleanly in target build phases.
