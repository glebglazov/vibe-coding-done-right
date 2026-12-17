import AppKit
import SwiftUI

/// The Audio tab's "Recordings" section: the Recording Store's switch, its
/// cap, what it holds, and the way to the folder.
struct RecordingsSettingsSection: View {
    @Bindable var store: FileRecordingStore

    @State private var isAskingToKeepOnSwitchOff = false
    @State private var isConfirmingDeleteAll = false

    var body: some View {
        Section {
            Toggle("Keep recent recordings", isOn: Binding(
                get: { store.isEnabled },
                set: { isOn in
                    if !isOn, store.summary.count > 0 {
                        isAskingToKeepOnSwitchOff = true
                    } else {
                        store.isEnabled = isOn
                    }
                }
            ))

            Picker("Keep up to", selection: $store.cap) {
                ForEach(RecordingStoreCap.allCases) { cap in
                    Text(cap.label).tag(cap)
                }
            }
            .disabled(!store.isEnabled)

            LabeledContent("Stored") {
                VStack(alignment: .trailing) {
                    Text(Self.describe(store.summary))
                    if store.summary.isFullOfPinned {
                        Text("Full of pinned recordings. New recordings are not kept.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            HStack {
                Button("Show in Finder") { showInFinder() }
                Spacer()
                Button("Delete All Recordings…", role: .destructive) {
                    isConfirmingDeleteAll = true
                }
                .disabled(store.summary.count == 0)
            }
        } header: {
            Text("Recordings")
        } footer: {
            Text("Keeps the audio of your last recordings on this Mac, to test transcription models on your own voice. The files do not sync to iCloud. When the store is full, VCDR deletes the oldest recording that is not pinned.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .confirmationDialog(
            "Delete stored recordings?",
            isPresented: $isAskingToKeepOnSwitchOff
        ) {
            Button("Keep") { store.isEnabled = false }
            Button("Delete", role: .destructive) {
                store.isEnabled = false
                Task { await store.deleteAll() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("VCDR stops keeping new recordings. The \(store.summary.count) stored recordings can stay on this Mac or be deleted now.")
        }
        .confirmationDialog(
            "Delete all \(store.summary.count) recordings?",
            isPresented: $isConfirmingDeleteAll
        ) {
            Button("Delete All Recordings", role: .destructive) {
                Task { await store.deleteAll() }
            }
        } message: {
            Text("Pinned recordings are deleted too. History keeps its text.")
        }
    }

    private func showInFinder() {
        try? RecordingDirectory(url: store.directory).ensureExists()
        NSWorkspace.shared.open(store.directory)
    }

    /// "37 recordings · 71 MB · 2 pinned".
    private static func describe(_ summary: RecordingStoreSummary) -> String {
        var parts = [
            summary.count == 1 ? "1 recording" : "\(summary.count) recordings",
            ByteCountFormatter.string(fromByteCount: summary.byteCount, countStyle: .file)
        ]
        if summary.pinnedCount > 0 {
            parts.append("\(summary.pinnedCount) pinned")
        }
        return parts.joined(separator: " · ")
    }
}
