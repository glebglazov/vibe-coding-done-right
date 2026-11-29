import Foundation

/// One model a Cloud AI Backend offers: the ID a request names, and the name a
/// person reads.
struct ModelOption: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

/// Lists the models a backend offers right now. The model picker asks it every
/// time it opens, so the list is never older than the screen showing it.
protocol ModelLister: Sendable {
    func models(apiKey: String) async throws -> [ModelOption]
}
