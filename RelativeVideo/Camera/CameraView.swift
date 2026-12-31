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
        .task {
            let name = AVCaptureSession.wasInterruptedNotification
            for await _ in NotificationCenter.default.notifications(named: name).map({ _ in }) {
                await model.stopRecording()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                // The system pauses and resumes the camera itself.
                Task {
                    await model.stopRecording()
                    // The system may shut down an idle writer in the background.
                    await model.engine.discardPreparedRecorder()
                }
            } else if newPhase == .active {
                if case .unavailable = model.phase {
                    // Access may have been allowed in Settings.
                    Task { await model.configure() }
                } else if model.phase == .ready {
                    Task { await model.engine.prepareRecorder() }
                }
            }
        }
    }
}

#Preview {
    CameraView()
}
