import SwiftUI

/// The searchable list of a backend's models. Picking one stores it and goes back
/// to the provider's screen.
struct ModelPickerView: View {
    @Bindable var picker: ModelPicker
    let apiKey: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let typed = picker.typedModelID {
                Section {
                    row(id: typed, name: "Use “\(typed)”")
                }
            }

            switch picker.phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity)
            case .failed(let message):
                Section {
                    Text(message)
                        .foregroundStyle(.secondary)
                    Button("Retry") {
                        Task { await picker.load(apiKey: apiKey) }
                    }
                }
                Section("Current") {
                    row(id: picker.selectedModel, name: picker.selectedModel)
                }
            case .loaded:
                Section {
                    ForEach(picker.visibleModels) { model in
                        row(id: model.id, name: model.name)
                    }
                }
            }
        }
        .searchable(text: $picker.query, prompt: "Search models")
        .navigationTitle("Model")
        .task { await picker.load(apiKey: apiKey) }
    }

    private func row(id: String, name: String) -> some View {
        Button {
            picker.select(id)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundStyle(.primary)
                    if name != id {
                        Text(id)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if id == picker.selectedModel {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
