import CoreMedia

/// A copy of captured sound, free to be processed away from the camera's queue.
struct AudioChunk: Sendable {
    let samples: [Float]
    let sampleRate: Double
    /// Capture time of the first sample.
    let time: CMTime
}
