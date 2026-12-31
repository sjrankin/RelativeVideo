import SwiftUI

/// Saving progress and messages, shown over the picture.
struct StatusBanner: View {
    let model: CameraViewModel

    var body: some View {
        if model.phase == .saving {
            Group {
                if let fraction = model.smoothingProgress {
                    ProgressView(value: fraction) {
                        Text("Interpolating… Keep the app open.")
                    }
                } else {
                    ProgressView("Saving…")
                }
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding()
        } else if let message = model.message {
            HStack {
                Text(message)
                if model.lastVideo != nil, !model.isLastVideoSaved {
                    Button("Try Again") {
                        Task { await model.saveLastVideo() }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding()
        }
    }
}
