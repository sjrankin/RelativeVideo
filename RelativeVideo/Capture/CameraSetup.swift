import AVFoundation

/// Everything that determines how the capture session is configured.
struct CameraSetup: Equatable, Sendable {
    var position: AVCaptureDevice.Position
    var mode: CaptureMode
    var factor: Int
    var includesAudio: Bool
    var boostsAudio = false

    var captureFrameRate: Int {
        mode.captureFrameRate(factor: factor)
    }

    /// Whether going from `previous` to this needs the camera and microphone connected again.
    func needsNewInputs(after previous: CameraSetup?) -> Bool {
        position != previous?.position || includesAudio != previous?.includesAudio
    }

    /// Whether going from `previous` to this changes anything about the capture session.
    func needsNewFormat(after previous: CameraSetup?) -> Bool {
        needsNewInputs(after: previous) || captureFrameRate != previous?.captureFrameRate
    }
}
