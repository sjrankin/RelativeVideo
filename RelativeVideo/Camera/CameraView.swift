import AVFoundation
import SwiftUI

struct CameraView: View {
    @State private var model = CameraViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack {
            TopBar(model: model)
            ZStack {
                CameraPreview(model: model)
                    .onTapGesture { location in
                        Task { await model.focus(at: location) }
                    }
                    .overlay {
                        if let marker = model.focusMarker {
                            FocusMarkerView()
                                .position(marker.location)
                                .allowsHitTesting(false)
                        }
                    }
                if case .unavailable(let reason) = model.phase {
                    ContentUnavailableView(
                        "Camera Unavailable",
                        systemImage: "video.slash",
                        description: Text(reason)
                    )
                }
            }
            .overlay(alignment: .bottom) {
                StatusBanner(model: model)
            }
            ControlPanel(model: model)
        }
        .background(.black)
        .preferredColorScheme(.dark)
        .task { await model.configure() }
        .task(id: model.phase) { await model.trackProgress() }
        .task(id: model.message) { await model.expireMessage() }
        .task {
            let name = AVCaptureSession.wasInterruptedNotification
            for await _ in NotificationCenter.default.notifications(named: name).map({ _ in }) {
                await model.stopRecording()
            }
        }
        .task(id: model.focusMarker?.id) {
            // A newer tap cancels this wait, so that its marker gets the full time.
            guard (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            model.hideFocusMarker()
        }
        .task {
            let name = AVCaptureDevice.subjectAreaDidChangeNotification
            for await _ in NotificationCenter.default.notifications(named: name).map({ _ in }) {
                await model.subjectAreaChanged()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                // The system pauses and resumes the camera itself.
                Task { await model.enteredBackground() }
            } else if newPhase == .active {
                Task { await model.becameActive() }
            }
        }
    }
}

#Preview {
    CameraView()
}
