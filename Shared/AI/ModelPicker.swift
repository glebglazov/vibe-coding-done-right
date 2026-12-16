import Foundation
import Observation

/// What the model picker of one Cloud AI Backend shows: the backend's live model
/// list, narrowed by what the person typed into search, and the model they
/// picked. A pick is stored in `ProviderModelChoice` straight away, so the next
/// AI call asks for it.
@MainActor
@Observable
final class ModelPicker {
    enum Phase: Equatable {
        case loading
        case loaded([ModelOption])
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    var query = ""
    private(set) var selectedModel: String
    /// Stored as soon as it changes, like a model pick.
    var reasoningEnabled: Bool {
        didSet { choice.setReasoningEnabled(reasoningEnabled, for: backend) }
    }
    /// Only OpenRouter takes a switch for reasoning.
    var offersReasoningSwitch: Bool { backend == .openrouter }

    private let backend: CloudAIBackend
    private let choice: ProviderModelChoice
    private let lister: any ModelLister

    init(backend: CloudAIBackend, choice: ProviderModelChoice, lister: any ModelLister) {
        self.backend = backend
        self.choice = choice
        self.lister = lister
        self.selectedModel = choice.model(for: backend)
        self.reasoningEnabled = choice.reasoningEnabled(for: backend)
    }

    /// Asks the backend for its models again. Runs every time the picker opens.
    func load(apiKey: String) async {
        phase = .loading
        do {
            phase = .loaded(try await lister.models(apiKey: apiKey))
        } catch {
            // Leaving the screen cancels the request; there is nobody to show the failure to.
            guard !Task.isCancelled else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    /// The listed models whose ID or name contains the search text.
    var visibleModels: [ModelOption] {
        guard case .loaded(let models) = phase else { return [] }
        let query = trimmedQuery
        guard !query.isEmpty else { return models }
        return models.filter {
            $0.id.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    /// The search text, offered as a model ID of its own when no listed model has
    /// exactly that ID — for a model the list leaves out, or a list that failed to load.
    var typedModelID: String? {
        let query = trimmedQuery
        guard !query.isEmpty, !query.contains(where: \.isWhitespace) else { return nil }
        if case .loaded(let models) = phase, models.contains(where: { $0.id == query }) { return nil }
        return query
    }

    func select(_ model: String) {
        choice.setModel(model, for: backend)
        selectedModel = model
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
