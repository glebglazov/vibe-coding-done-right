import SwiftUI
import UIKit

/// A file the share sheet is about to offer.
struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// The system share sheet for one file. `onDone` runs when the sheet closes,
/// whether or not the user shared.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let file: SharedFile
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onDone() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
