import SwiftUI
import UIKit

/// The system share sheet. `ShareLink` does not say when sharing is over, so it cannot close its
/// sheet then; this can.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    let finished: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { activity, completed, _, _ in
            // Backing out of one choice, such as a message not sent, returns to the choices.
            if completed || activity == nil {
                finished()
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
