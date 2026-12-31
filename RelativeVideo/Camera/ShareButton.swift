import SwiftUI

/// Shares the last recording. Disabled until there is one.
struct ShareButton: View {
    let url: URL?

    var body: some View {
        Group {
            if let url {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            } else {
                Button("Share", systemImage: "square.and.arrow.up") {}
                    .disabled(true)
            }
        }
        .labelStyle(.iconOnly)
        .font(.title)
    }
}
