import SwiftUI

struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(
            isRecording ? "Stop Recording" : "Start Recording",
            systemImage: isRecording ? "stop.circle.fill" : "record.circle",
            action: action
        )
        .labelStyle(.iconOnly)
        .font(.system(.largeTitle))
        .imageScale(.large)
        .foregroundStyle(.red)
        .opacity(isEnabled ? 1 : 0.35)
    }
}
