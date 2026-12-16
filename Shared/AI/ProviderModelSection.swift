import SwiftUI

/// The Model row of a provider's screen: the model AI calls ask for, opening the
/// searchable list. The provider's screen shows it only once a key is set, since
/// the list comes from the backend and needs the key.
struct ProviderModelSection: View {
    @Bindable var picker: ModelPicker
    let apiKey: String

    var body: some View {
        Section {
            NavigationLink {
                ModelPickerView(picker: picker, apiKey: apiKey)
            } label: {
                Text(picker.selectedModel)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if picker.offersReasoningSwitch {
                Toggle("Reasoning", isOn: $picker.reasoningEnabled)
            }
        } header: {
            Text("Model")
        } footer: {
            if picker.offersReasoningSwitch {
                Text("The list comes live from the provider each time you open it. "
                    + "Reasoning makes a model slower, often past the AI time limit; "
                    + "turn it on only for a model that must reason.")
            } else {
                Text("The list comes live from the provider each time you open it.")
            }
        }
    }
}
