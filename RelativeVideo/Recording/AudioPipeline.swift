import CoreMedia
import Foundation

/// Hands sound to an `AudioTrack` in order, without making the caller wait.
struct AudioPipeline {
    private let track: AudioTrack
    private let continuation: AsyncStream<(AudioChunk, CMTime)>.Continuation
    private let task: Task<Bool, any Error>

    init(url: URL, timeScale: Double, isBoosted: Bool) throws {
        let track = try AudioTrack(url: url, timeScale: timeScale, isBoosted: isBoosted)
        let (stream, continuation) = AsyncStream.makeStream(of: (AudioChunk, CMTime).self)
        self.track = track
        self.continuation = continuation
        task = Task(priority: .userInitiated) {
            for await (chunk, start) in stream {
                try await track.append(chunk, start: start)
            }
            try Task.checkCancellation()
            return try await track.finish()
        }
    }

    /// - Parameters:
    ///   - chunk: Captured sound.
    ///   - start: Capture time of the first video frame.
    func append(_ chunk: AudioChunk, start: CMTime) {
        continuation.yield((chunk, start))
    }

    /// Waits for all the sound to be written. Returns whether there was any.
    func finish() async throws -> Bool {
        continuation.finish()
        return try await task.value
    }

    func cancel() {
        task.cancel()
        continuation.finish()
        Task { [track] in await track.cancel() }
    }
}
