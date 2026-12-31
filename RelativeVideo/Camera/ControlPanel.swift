import SwiftUI

/// Speed and mode pickers, with the share and record buttons.
struct ControlPanel: View {
    let model: CameraViewModel

    var body: some View {
        VStack {
            Picker(
                "Speed",
                selection: Binding(
                    get: { model.factor },
                    set: { value in Task { await model.select(factor: value) } }
                )
            ) {
                ForEach(model.factors, id: \.self) { factor in
                    Text(model.mode == .slowMotion ? "\(factor)× slower" : "\(factor)×")
                        .tag(factor)
                }
            }
            .pickerStyle(.segmented)

            Picker(
                "Mode",
                selection: Binding(
                    get: { model.mode },
                    set: { value in Task { await model.select(mode: value) } }
                )
            ) {
                ForEach(CaptureMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            RecordButton(isRecording: model.phase == .recording) {
                Task { await model.toggleRecording() }
            }
            .disabled(model.phase != .ready && model.phase != .recording)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) {
                ShareButton(url: model.phase == .ready ? model.lastVideo : nil)
            }
        }
        .disabled(model.phase == .saving)
        .padding(.horizontal)
    }
}
