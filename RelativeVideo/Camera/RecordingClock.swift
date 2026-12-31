import SwiftUI

/// Time spent recording, and how long the resulting video is.
struct RecordingClock: View {
    let elapsed: Double
    let outputDuration: Double

    var body: some View {
        Text("\(Text(format(elapsed)).foregroundStyle(.red)) → \(format(outputDuration)) video")
            .monospacedDigit()
            .bold()
    }

    private func format(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
