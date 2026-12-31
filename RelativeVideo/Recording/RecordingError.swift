import Foundation

enum RecordingError: LocalizedError {
    case cannotConfigureWriter
    case noFrames
    case audioConversionFailed
    case interpolationFailed
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .cannotConfigureWriter: "The video file could not be set up."
        case .noFrames: "The recording was too short to save."
        case .audioConversionFailed: "The sound could not be processed."
        case .interpolationFailed: "The in-between frames could not be made."
        case .writerFailed(let reason): "The video could not be written. \(reason)"
        }
    }
}
