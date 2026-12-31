import Foundation

/// Timing of one recording, for tracking down stalls. Times are in seconds.
struct RecordingDiagnostics: Sendable {
    /// How long it took to get a recorder after the record button was tapped.
    var startup = 0.0
    var wasPrepared = false
    /// The speed and camera frame rate being recorded.
    var settings = ""
    /// Frames the camera delivered that the encoder was not ready to take.
    var encoderSkippedFrames = 0
    var soundPieces = 0
    /// The loudest sample recorded, where 1 is full scale.
    var soundPeak: Float = 0
    /// Why the camera dropped frames, and how many for each reason.
    private(set) var dropReasons: [String: Int] = [:]
    private(set) var firstDropTime: Double?
    private(set) var longestAudio = 0.0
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

    mutating func appendedAudio(duration: Double) {
        longestAudio = max(longestAudio, duration)
    }

    mutating func dropped(reason: String) {
        droppedFrames += 1
        dropReasons[reason, default: 0] += 1
        firstDropTime = firstDropTime ?? latestElapsed
        lastDropTime = latestElapsed
    }

    var summary: String {
        func ms(_ seconds: Double) -> String {
            "\((seconds * 1000).formatted(.number.precision(.fractionLength(1)))) ms"
        }
        let reasons = dropReasons.sorted { $0.key < $1.key }
            .map { "\($0.key) \($0.value)" }
            .joined(separator: ", ")
        return """
            Recording: \(settings), startup \(ms(startup)) (prepared: \(wasPrepared)), \
            \(frames) frames, \(encoderSkippedFrames) skipped by encoder, \
            \(droppedFrames) dropped by camera [\(reasons)] \
            (first at \(ms(firstDropTime ?? 0)), last at \(ms(lastDropTime))), \
            longest frame \(ms(longestAppend)) at \(ms(longestAppendTime)), \
            longest sound \(ms(longestAudio)), \
            \(soundPieces) pieces of sound, peak \(soundPeak)
            """
    }
}
