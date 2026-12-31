import SwiftUI

/// Sound options, recording clock, and camera switch.
struct TopBar: View {
    let model: CameraViewModel

    var body: some View {
        HStack {
            Toggle(
                "Sound",
                systemImage: model.recordsSound ? "mic.fill" : "mic.slash.fill",
                isOn: Binding(
                    get: { model.recordsSound },
                    set: { value in Task { await model.setRecordsSound(value) } }
                )
            )
            .toggleStyle(.button)
            .disabled(model.isBusy)

            // Makes room for the clock while recording.
            if model.phase != .recording {
                Toggle(
                    "Boost",
                    systemImage: "speaker.wave.3.fill",
                    isOn: Binding(
                        get: { model.boostsSound },
                        set: { value in Task { await model.setBoostsSound(value) } }
                    )
                )
                .toggleStyle(.button)
                .disabled(model.isBusy || !model.recordsSound)
            }

            Spacer()

            if model.phase == .recording {
                RecordingClock(elapsed: model.elapsed, outputDuration: model.outputDuration)
                Spacer()
            }

            Button("Switch Camera", systemImage: "arrow.triangle.2.circlepath.camera") {
                Task { await model.switchCamera() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .disabled(model.isBusy)
        }
        .padding(.horizontal)
    }
}
