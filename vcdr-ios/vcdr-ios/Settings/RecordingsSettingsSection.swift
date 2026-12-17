import SwiftUI

/// Settings' "Recordings" section: the Recording Store's switch, its cap,
/// what it holds, and the ways to take the files out or delete them.
struct RecordingsSettingsSection: View {
    let store: any RecordingStore
    @State private var export: RecordingsExportModel
    @State private var isAskingToKeepOnSwitchOff = false
    @State private var isConfirmingDeleteAll = false

    init(store: any RecordingStore, history: @escaping () -> (any ConversationReading)?) {
        self.store = store
        _export = State(initialValue: RecordingsExportModel(store: store, history: history))
    }

    var body: some View {
        Section {
            Toggle("Keep recent recordings", isOn: isEnabled)

            Picker("Keep up to", selection: cap) {
                ForEach(RecordingStoreCap.allCases) { cap in
                    Text(cap.label).tag(cap)
                }
            }
            .disabled(!store.isEnabled)

            LabeledContent("Stored") {
                VStack(alignment: .trailing) {
                    Text(store.summary.label)
                    if store.summary.isFullOfPinned {
                        Text("Full of pinned recordings. New recordings are not kept.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Button {
                Task { await export.export() }
            } label: {
                HStack {
                    Text("Export All Recordings…")
                    if export.state == .preparing {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(store.summary.count == 0 || export.state == .preparing)

            if export.state == .failed {
                Text("The export did not finish. Try again.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Button("Delete All Recordings…", role: .destructive) {
                isConfirmingDeleteAll = true
            }
            .disabled(store.summary.count == 0)
        } header: {
            Text("Recordings")
        } footer: {
            Text("Keeps the audio of your last recordings on this iPhone, to test transcription models on your own voice. The files are not in iCloud and not in iCloud Backup. When the store is full, VCDR deletes the oldest recording that is not pinned.")
        }
        .confirmationDialog("Delete stored recordings?", isPresented: $isAskingToKeepOnSwitchOff) {
            Button("Keep") { store.isEnabled = false }
            Button("Delete", role: .destructive) {
                store.isEnabled = false
                Task { await store.deleteAll() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("VCDR stops keeping new recordings. The \(store.summary.count) stored recordings can stay on this iPhone or be deleted now.")
        }
        .confirmationDialog("Delete all \(store.summary.count) recordings?", isPresented: $isConfirmingDeleteAll) {
            Button("Delete All Recordings", role: .destructive) {
                Task { await store.deleteAll() }
            }
        } message: {
            Text("Pinned recordings are deleted too. History keeps its text.")
        }
        .sheet(item: $export.archive) { file in
            ActivityShareSheet(file: file) { export.finishSharing() }
        }
    }

    private var isEnabled: Binding<Bool> {
        Binding(
            get: { store.isEnabled },
            set: { isOn in
                if !isOn, store.summary.count > 0 {
                    isAskingToKeepOnSwitchOff = true
                } else {
                    store.isEnabled = isOn
                }
            }
        )
    }

    private var cap: Binding<RecordingStoreCap> {
        Binding(get: { store.cap }, set: { store.cap = $0 })
    }
}
