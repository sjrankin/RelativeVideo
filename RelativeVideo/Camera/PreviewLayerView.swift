import AVFoundation
import UIKit

/// A view backed by a capture preview layer, kept upright for the current camera.
final class PreviewLayerView: UIView {
    override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?

    var previewLayer: AVCaptureVideoPreviewLayer? {
        layer as? AVCaptureVideoPreviewLayer
    }

    var captureRotationDegrees: Double {
        coordinator.map { Double($0.videoRotationAngleForHorizonLevelCapture) } ?? 90
    }

    func follow(cameraID: String?) {
        guard let cameraID, let device = AVCaptureDevice(uniqueID: cameraID) else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(
            device: device,
            previewLayer: previewLayer
        )
        self.coordinator = coordinator
        observation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.initial, .new]
        ) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor in self?.rotatePreview(to: angle) }
        }
    }

    private func rotatePreview(to angle: CGFloat) {
        guard let connection = previewLayer?.connection,
              connection.isVideoRotationAngleSupported(angle)
        else { return }
        connection.videoRotationAngle = angle
    }
}
