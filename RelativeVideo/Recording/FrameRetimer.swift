import Foundation

/// Places captured video frames on the fixed frame grid of the saved video.
struct FrameRetimer: Sendable {
    let timeScale: Double
    let frameRate: Int
    private(set) var lastFrameIndex = -1

    init(timeScale: Double, frameRate: Int = CaptureMode.playbackFrameRate) {
        self.timeScale = timeScale
        self.frameRate = frameRate
    }

    /// - Parameter elapsed: Seconds between the start of the recording and the captured frame.
    /// - Returns: The frame number in the saved video, or `nil` if the frame is to be skipped.
    mutating func frameIndex(forElapsed elapsed: Double) -> Int? {
        let index = Int((elapsed * timeScale * Double(frameRate)).rounded())
        guard index > lastFrameIndex else { return nil }
        lastFrameIndex = index
        return index
    }
}
