import Foundation

enum CameraError: LocalizedError {
    case cameraDenied
    case noCamera
    case cannotConfigure
    case unsupportedSpeed

    var errorDescription: String? {
        switch self {
        case .cameraDenied: "Allow camera access in Settings to record videos."
        case .noCamera: "No camera is available on this device."
        case .cannotConfigure: "The camera could not be set up."
        case .unsupportedSpeed: "This camera does not support that speed."
        }
    }
}
