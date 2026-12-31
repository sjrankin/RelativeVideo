import Foundation

/// Timing of one recording, for tracking down stalls. Times are in seconds.
struct RecordingDiagnostics: Sendable {
    /// How long it took to get a recorder after the record button was tapped.
    var startup = 0.0
    var wasPrepared = false
    private(set) var frames = 0
    private(set) var droppedFrames = 0
    private(set) var longestAppend = 0.0
    private(set) var longestAppendTime = 0.0
    private(set) var lastDropTime = 0.0
    private var firstTimestamp: Double?
    private var latestElapsed = 0.0

    /// - Parameters:
    ///   - timestamp: Capture time of the buffer.
    ///   - duration: How long the recorder took to accept it.
    mutating func appended(timestamp: Double, duration: Double) {
        let start = firstTimestamp ?? timestamp
        firstTimestamp = start
        latestElapsed = timestamp - start
        frames += 1
        if duration > longestAppend {
            longestAppend = duration
            longestAppendTime = latestElapsed
        }
    }

    mutating func dropped() {
        droppedFrames += 1
        lastDropTime = latestElapsed
    }

    var summary: String {
        func ms(_ seconds: Double) -> String {
            "\((seconds * 1000).formatted(.number.precision(.fractionLength(1)))) ms"
        }
        return """
            Recording: startup \(ms(startup)) (prepared: \(wasPrepared)), \
            \(frames) frames, \(droppedFrames) dropped (last at \(ms(lastDropTime))), \
            longest frame \(ms(longestAppend)) at \(ms(longestAppendTime))
            """
    }
}
