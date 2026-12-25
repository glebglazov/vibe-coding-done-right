import SwiftUI

struct ProvidersView: View {
    var body: some View {
        List {
            providerRow(.anthropic)
            providerRow(.openai)
            providerRow(.gemini)
            providerRow(.openrouter)
            if AIProcessingSettings.isAFMAvailable {
                appleRow
            }
        }
        .navigationTitle("Providers")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func providerRow(_ backend: CloudAIBackend) -> some View {
        let provider = AIProvider.cloud(backend)
        return NavigationLink {
            ProviderDetailView(backend: backend, apiKey: key(for: backend))
        } label: {
            HStack {
                Text(provider.displayName)
                Spacer()
                if provider.isConfigured {
                    Text("Configured")
                        .font(.subheadline)
                        .foregroundStyle(.green)
                } else {
                    Text("Not configured")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The Secret Store seam every other reader goes through, as an editable field.
    private func key(for backend: CloudAIBackend) -> Binding<String> {
        Binding(
            get: { AIProcessingSettings.apiKey(for: .cloud(backend)) },
            set: { newKey in
                AIProcessingSettings.setAPIKey(newKey, for: backend)
                syncAIConfigured()
            }
        )
    }

    private func syncAIConfigured() {
        DefaultSettings.setAIConfigured(AIProcessingSettings.hasAICapability)
    }

    private var appleRow: some View {
        HStack {
            Text(AIProvider.apple.displayName)
            Spacer()
            Text("Available")
                .font(.subheadline)
                .foregroundStyle(.green)
        }
    }
}

private struct ProviderDetailView: View {
    let backend: CloudAIBackend
    @Binding var apiKey: String
    @State private var modelPicker: ModelPicker
    @State private var isEditing = false
    @FocusState private var isFocused: Bool
    @State private var consent = AISharingConsent.current

    init(backend: CloudAIBackend, apiKey: Binding<String>) {
        self.backend = backend
        self._apiKey = apiKey
        self._modelPicker = State(initialValue: ModelPicker(
            backend: backend,
            choice: ProviderModelChoice(),
            lister: CloudModelLister(backend: backend)
        ))
    }

    var body: some View {
        Form {
            sharingSection

            if consent.isAllowed(for: backend) {
                keySections
            }

            if !apiKey.isEmpty {
                removeKeySection
            }
        }
        .navigationTitle(backend.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if consent.isAllowed(for: backend), apiKey.isEmpty {
                isEditing = true
                isFocused = true
            }
        }
    }

    /// The disclosure comes before the key field: no text goes to the provider
    /// until the user has read what goes and allowed it.
    private var sharingSection: some View {
        Section {
            Text("When AI is on, or when you process a dictation again with AI, VCDR sends \(backend.displayName) the text of the dictation, the instructions for the AI, and the words and notes in your Dictionary, so that \(backend.displayName) can rewrite the text. VCDR sends no audio. The terms and privacy policy of \(backend.displayName) apply to this text.")
                .font(.subheadline)
            if consent.isAllowed(for: backend) {
                Button("Stop Sending Text to \(backend.displayName)", role: .destructive) {
                    AIProcessingSettings.setSharingAllowed(false, for: backend)
                    isEditing = false
                }
            } else {
                Button("Allow Sending Text to \(backend.displayName)") {
                    AIProcessingSettings.setSharingAllowed(true, for: backend)
                    if apiKey.isEmpty {
                        isEditing = true
                        isFocused = true
                    }
                }
            }
        } header: {
            Text("Sharing with \(backend.displayName)")
        } footer: {
            Link("VCDR Privacy Policy", destination: ReleaseSite.privacyPolicy)
        }
    }

    @ViewBuilder
    private var keySections: some View {
        Section {
            if isEditing {
                TextField("API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .focused($isFocused)
                    .onSubmit { isEditing = false }
            } else {
                Text(apiKey.maskedAsSecret)
                    .foregroundStyle(apiKey.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isEditing = true
                        isFocused = true
                    }
            }
        } header: {
            Text("API Key")
        } footer: {
            Text("Enter your \(backend.displayName) API key to enable this provider.")
        }

        if !apiKey.isEmpty {
            ProviderModelSection(picker: modelPicker, apiKey: apiKey)
        }
    }

    private var removeKeySection: some View {
        Section {
            Button("Remove Key", role: .destructive) {
                apiKey = ""
                isEditing = false
            }
        }
    }
}
