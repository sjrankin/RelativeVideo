import SwiftUI

/// Shares the last recording. Disabled until there is one.
struct ShareButton: View {
    let url: URL?
    @State private var isSharing = false

    var body: some View {
        Group {
            if let url {
                Button("Share", systemImage: "square.and.arrow.up") {
                    isSharing = true
                }
                .sheet(isPresented: $isSharing) {
                    ShareSheet(url: url) { isSharing = false }
                        .presentationDetents([.medium, .large])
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
