import Foundation

struct FinishedRecording: Sendable {
    let url: URL
    /// The video needed new in-between frames, but they could not be made, so frames repeat.
    let isMissingSmoothing: Bool
}
