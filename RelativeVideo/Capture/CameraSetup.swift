import AVFoundation

/// Everything that determines how the capture session is configured.
struct CameraSetup: Equatable, Sendable {
    var position: AVCaptureDevice.Position
    var mode: CaptureMode
    var factor: Int
    var includesAudio: Bool
}
