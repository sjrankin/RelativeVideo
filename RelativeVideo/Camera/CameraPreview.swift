import AVFoundation
import SwiftUI

/// Live camera picture. SwiftUI has no native capture preview, so this wraps the UIKit layer.
struct CameraPreview: UIViewRepresentable {
    let model: CameraViewModel

    func makeUIView(context: Context) -> PreviewLayerView {
        let view = PreviewLayerView()
        view.previewLayer?.session = model.engine.session
        // Shows exactly what will be recorded.
        view.previewLayer?.videoGravity = .resizeAspect
        model.captureRotationDegrees = { [weak view] in view?.captureRotationDegrees ?? 90 }
        model.devicePoint = { [weak view] location in
            view?.previewLayer?.captureDevicePointConverted(fromLayerPoint: location)
        }
        return view
    }

    func updateUIView(_ view: PreviewLayerView, context: Context) {
        view.follow(cameraID: model.cameraID)
    }
}
