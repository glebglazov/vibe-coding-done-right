import SwiftUI

struct MenuBarView: View {
    let dependencies: AppDependencies
    @Environment(\.openWindow) private var openWindow

    private static let previewLineLimit = 2
    @State private var showCopied = false
    @State private var allStyles: [Style] = []

    var body: some View {
        VStack(alignment: .leading) {
            // The model can still be preparing while a recording runs, and its
            // line then stays above the button.
            if !isRecording || !dependencies.isTranscriptionReady {
                HStack {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(statusText)
                }
            }

            if isRecording {
                Button("Stop Recording") {
                    dependencies.session.stopRecordingAndTranscribe()
                }
            }

            if case .failed = dependencies.readiness {
                Button("Try Again") {
                    Task { await dependencies.retryModelPreparation() }
                }
            }

            if let latest = dependencies.transcriptionHistory.latestConversation {
                Divider()

                Button {
                    ClipboardHelper.writeString(latest.copyableText)
                    CopiedFeedback.trigger { showCopied = $0 }
                } label: {
                    VStack(alignment: .leading) {
                        Text(latest.previewText)
                            .lineLimit(Self.previewLineLimit)
                            .truncationMode(.tail)
                        Group {
                            if showCopied {
                                Text("Copied!")
                                    .foregroundStyle(.green)
                            } else {
                                Text("Click to copy")
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .font(.caption2)
                        .animation(.easeInOut, value: showCopied)
                    }
                }
                .buttonStyle(.plain)
            }

            Divider()

            let mode = dependencies.settings.activeMode
            let dest = dependencies.settings.outputDestination(for: mode.defaultOutputDestinationID)
            Text("Mode: \(buildModeLabel(modeName: mode.name, parameterLabels: mode.defaultParameterLabels, destinationSymbol: dest.symbol))")
                .foregroundStyle(.secondary)

            Text("Hotkey: \(hotkeyDisplay)")
                .foregroundStyle(.secondary)

            // Style section with current style and submenu
            StyleSection(
                styleResolution: dependencies.styleResolution,
                allStyles: allStyles
            )
            .task {
                await loadStyles()
            }

            Divider()

            Button("Settings...") {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }

            if dependencies.updater.isAvailable {
                Button("Check for Updates…") {
                    dependencies.updater.checkForUpdates()
                }
                .disabled(!dependencies.updater.canCheckForUpdates)
            }

            Button("Quit VCDR") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }

    private var isRecording: Bool {
        dependencies.session.status.phase == .recording
    }

    private var statusText: String {
        switch dependencies.readiness {
        case .preparing(let label): return label
        case .failed(let failure): return failure.message
        case .ready: return dependencies.session.status.statusText
        }
    }

    private var statusColor: Color {
        switch dependencies.readiness {
        case .ready: .green
        case .preparing: .orange
        case .failed: .red
        }
    }

    private var hotkeyDisplay: String {
        let binding = dependencies.settings.toggleRecordingHotkey
        guard binding.isAssigned else { return "Not set" }
        return binding.displayString
    }

    private func loadStyles() async {
        allStyles = await dependencies.styleRegistry.allStyles()
    }
}

// MARK: - Style Section

private struct StyleSection: View {
    let styleResolution: StyleResolutionPipeline
    let allStyles: [Style]

    var body: some View {
        Menu {
            if styleResolution.hasActiveOverride {
                Button {
                    styleResolution.clearOverride()
                } label: {
                    Label("Reset to App Style", systemImage: "arrow.uturn.backward")
                }

                Divider()
            }

            ForEach(allStyles) { style in
                Button {
                    styleResolution.activateOverride(style)
                } label: {
                    HStack {
                        Text(style.name)
                        Spacer()
                        if style.id == styleResolution.currentStyle.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack {
                Text("Style: \(styleDisplayText)")
                    .foregroundStyle(.secondary)
                if styleResolution.hasActiveOverride {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(Color.accentColor)
                        .font(.caption2)
                }
            }
        }
    }

    private var styleDisplayText: String {
        if styleResolution.hasActiveOverride {
            return "\(styleResolution.currentStyle.name) (Override)"
        }
        return styleResolution.currentStyle.name
    }
}

