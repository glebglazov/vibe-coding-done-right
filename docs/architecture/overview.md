# Project Overview

VCDR is a minimal macOS menu bar voice transcription app. Toggle a global hotkey to record, toggle again to transcribe (via the Default Transcription Model), then execute an action (paste or run a bash command).

**Tech stack:** Swift 6 (strict concurrency), SwiftUI, AVFoundation, Carbon `RegisterEventHotKey` for global hotkeys, FluidAudio (Parakeet Ultra CoreML), WhisperKit (six multilingual Whisper checkpoints, Tiny through Large v3 Turbo, CoreML) and sherpa-onnx (GigaAM v4, ONNX on the CPU, macOS only) for transcription.

**Target:** macOS 15.0+ (Sequoia), no App Sandbox.

## Build

```bash
xcodebuild -scheme vcdr-mac -destination 'platform=macOS' build
```

## Test

```bash
xcodebuild test -scheme vcdr-mac -destination 'platform=macOS' -quiet
```

One suite, or one test, by name:

```bash
xcodebuild test -scheme vcdr-mac -destination 'platform=macOS' \
  -only-testing:vcdr-macTests/CaptureSessionHotkeyRebindingTests
```

`-quiet` still lets the app's own `os_log` output through, so pipe it through
`grep -vF 'AX capture: no focused element'` if the noise gets in the way, and
grep for `✘` / `Test run with` to read the result.

### Tests must not need a permission grant

The tests run inside their own `VCDR.app` in DerivedData, not the app you
installed. Accessibility and Microphone are granted per app identity, so that
host never inherits a grant from a release build, and re-signing it drops any
grant it did have. A test that reaches a path guarded by `AXIsProcessTrusted()`
therefore fails on every machine sooner or later.

Route around it rather than granting the host: `CaptureSessionTestEnvironment`
points the active Mode at the built-in Copy destination so the paste path (which
simulates Cmd+V through a CGEvent) never runs. Do the same in any new test —
assert against Copy, a bash destination, or the recorded history, never against
a real paste.

Tests run as a hosted unit test bundle inside the app process (`BUNDLE_LOADER`). When the app sees `XCTestBundlePath`, it starts an empty test host instead of VCDR: it builds no `AppDependencies`, so it claims no hotkey and loads no model, it does not take the instance lock or ask the running VCDR to quit, and its log goes to a temporary directory. The test host shares the bundle ID and the Application Support folder of the VCDR you run, so it must leave both alone.

Parallel testing is disabled in the scheme — tests share `UserDefaults` state via `StyleRegistry` and other components.

## Project Structure

```
vcdr/
├── vcdrApp.swift                    # App entry point: MenuBarExtra + Settings window
├── App/AppDependencies.swift        # DI container — all services wired here
├── Core/
│   ├── Logging/Logger+Extensions.swift   # OSLog categories
│   └── Settings/
│       ├── AppSettings.swift             # UserDefaults-backed @Observable settings
│       └── Mode.swift                    # Mode model + text transform pipeline
├── Transcription/
│   ├── TranscriptionProvider.swift       # Protocol
│   ├── TranscriptionProviderRegistry.swift # The models macOS offers, one resident provider each
│   ├── TranscriptionLibrary.swift        # What is installed, what it costs, install and remove
│   ├── EffectiveTranscription+Mode.swift # Resolves what a Mode records with, the one place that happens on macOS
│   │   # What a family accepts, what it has been told, what a Mode has
│   │   # overridden and what a model is doing live in Shared/Transcription/:
│   │   # TranscriptionModelFamily, TranscriptionModelCapability, LanguageHint,
│   │   # TranscriptionOverride (a mode's own model and sparse settings patch,
│   │   # shared because iOS Prompt Modes override the same way),
│   │   # TranscriptionSettingOrigin, TranscriptionModelSettings
│   │   # (keyed by family, so every Whisper shares one set — docs/adr/0020),
│   │   # TranscriptionModelState (a model's own state as a Library row shows
│   │   # it, and why a removal is refused), TranscriptionModelFiles (an
│   │   # install's size on disk, and its deletion), ModelFileDownload
│   │   # (downloads a model published as plain files, each checked by its
│   │   # hash), WhisperCheckpoint (the
│   │   # weights argmax publishes, and which model each one is) and
│   │   # ModelReadiness with the narrator that words the Preparation
│   │   # Heartbeat — both products show the same Library, so both read the
│   │   # same wording
│   ├── ParakeetProvider.swift            # FluidAudio Parakeet implementation (actor)
│   ├── WhisperProvider.swift             # WhisperKit implementation, one actor per checkpoint
│   ├── TinyASRProvider.swift             # TinyASR for English, Russian and Ukrainian (actor, docs/adr/0033)
│   ├── GigaAMProvider.swift              # GigaAM v4 through sherpa-onnx (actor, docs/adr/0032)
│   └── QuietPointSegmenter.swift         # Cuts a long recording at quiet points, for a model with a limited window
├── Audio/
│   ├── AudioRecorder.swift               # Hands out one recording per start, feeds the waveform
│   ├── MicrophoneCapture.swift           # One recording's AVAudioEngine, bound to the preferred input; never changes the Mac's default input
│   └── RecordingFileWriter.swift         # Device buffers → 16kHz mono 16-bit WAV, level, time to first sound
├── Hotkeys/
│   ├── CarbonHotkeyRegistry.swift        # Claims key combos; survives Secure Input
│   └── SuspendableHotkeyRegistry.swift   # The registry every owner claims through; drops and restores every claim at once
├── Actions/
│   ├── PostTranscriptionAction.swift     # Protocol
│   ├── AccessibilityGrant.swift          # Has the grant? Plus the app's one request for it
│   ├── PasteAction.swift                 # Clipboard + focus restore + simulated Cmd+V
│   └── BashAction.swift                  # Shell command + clipboard copy + optional paste
├── Orchestration/
│   ├── RecordingCoordinator.swift    # State machine: idle→recording→transcribing→executing
│   └── CaptureCoordinator.swift      # Capture view lifecycle + submission pipeline
└── UI/
    ├── MenuBarView.swift
    ├── SettingsView.swift
    ├── ShortcutRecorderRow.swift
    ├── CapturePanel.swift            # Unified capture panel (NSPanel controller)
    ├── CaptureView.swift             # Capture SwiftUI view
    ├── CaptureViewModel.swift        # Capture view model
    └── RecordingIndicator.swift      # Floating indicator for quick action mode
```
