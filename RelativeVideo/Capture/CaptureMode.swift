import Foundation

/// The kind of video being recorded.
enum CaptureMode: String, CaseIterable, Identifiable, Sendable {
    case slowMotion
    case timeLapse

    /// Frame rate of every saved video.
    static let playbackFrameRate = 30
    /// The fastest the camera is asked to run. Slow motion beyond what this rate can fill
    /// shows each captured frame more than once.
    static let maximumCaptureFrameRate = 240

    var id: Self { self }

    var title: String {
        switch self {
        case .slowMotion: "Slow Motion"
        case .timeLapse: "Time-Lapse"
        }
    }

    /// The speed levels this mode can offer. For slow motion, a level of 4 means four times
    /// slower; for time-lapse it means four times faster.
    var factors: [Int] {
        switch self {
        case .slowMotion: [2, 4, 8, 16]
        case .timeLapse: [2, 5, 10, 15, 30]
        }
    }

    var defaultFactor: Int {
        switch self {
        case .slowMotion: 4
        case .timeLapse: 10
        }
    }

    /// The number that captured durations are multiplied by to get durations in the saved video.
    func timeScale(factor: Int) -> Double {
        switch self {
        case .slowMotion: Double(factor)
        case .timeLapse: 1 / Double(factor)
        }
    }

    /// The frame rate the camera must run at.
    func captureFrameRate(factor: Int) -> Int {
        switch self {
        case .slowMotion: min(Self.playbackFrameRate * factor, Self.maximumCaptureFrameRate)
        case .timeLapse: Self.playbackFrameRate
        }
    }
}
