import AVFoundation
import Observation
import Photos
import UIKit

/// State and actions of the camera screen.
@MainActor
@Observable
final class CameraViewModel {
    static let soundKey = "recordsSound"

    private(set) var phase = RecordingPhase.preparing
    private(set) var mode = CaptureMode.slowMotion
    private(set) var position = AVCaptureDevice.Position.back
    private(set) var supportedFactors: [CaptureMode: [Int]] = [:]
    private(set) var cameraID: String?
    private(set) var elapsed = 0.0
    private(set) var outputDuration = 0.0
    /// The most recent finished video, available for sharing.
    private(set) var lastVideo: URL?
    private(set) var isLastVideoSaved = false
    private(set) var message: String?
    /// Fraction of in-between frames made, while saving a video that needs them.
    private(set) var smoothingProgress: Double?

    var recordsSound: Bool {
        didSet { defaults.set(recordsSound, forKey: Self.soundKey) }
    }

    /// Clockwise degrees that make a recording upright; supplied by the preview.
    var captureRotationDegrees: () -> Double = { 90 }

    let engine = CaptureEngine()

    private var chosenFactors: [CaptureMode: Int] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recordsSound = defaults.object(forKey: Self.soundKey) as? Bool ?? true
    }

    var factors: [Int] {
        supportedFactors[mode] ?? mode.factors
    }

    var factor: Int {
        let wanted = chosenFactors[mode] ?? mode.defaultFactor
        let available = factors
        if available.contains(wanted) { return wanted }
        return available.min { abs($0 - wanted) < abs($1 - wanted) } ?? wanted
    }

    var isBusy: Bool {
        phase == .recording || phase == .saving || phase == .preparing
    }

    func select(mode newMode: CaptureMode) async {
        guard !isBusy, newMode != mode else { return }
        mode = newMode
        await configure()
    }

    func select(factor newFactor: Int) async {
        guard !isBusy, newFactor != factor else { return }
        chosenFactors[mode] = newFactor
        await configure()
    }

    func setRecordsSound(_ newValue: Bool) async {
        guard !isBusy else { return }
        recordsSound = newValue
        await configure()
    }

    func switchCamera() async {
        guard !isBusy else { return }
        position = position == .back ? .front : .back
        supportedFactors = [:]
        await configure()
    }

    /// Asks for permissions and starts the camera.
    func configure() async {
        guard phase != .recording, phase != .saving else { return }
        phase = .preparing
        message = nil
        do {
            // Checked first so that a device without a camera is not reported as access denied.
            guard await engine.hasCamera(position: position) else { throw CameraError.noCamera }
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                throw CameraError.cameraDenied
            }
            var includesAudio = false
            if recordsSound {
                includesAudio = await AVCaptureDevice.requestAccess(for: .audio)
                if !includesAudio {
                    message = "Recording without sound. Allow microphone access in Settings."
                }
            }
            await engine.setFailureHandler { [weak self] reason in
                Task { @MainActor in self?.recordingFailed(reason) }
            }
            supportedFactors = await engine.supportedFactors(position: position)
            let setup = CameraSetup(
                position: position,
                mode: mode,
                factor: factor,
                includesAudio: includesAudio
            )
            cameraID = try await engine.configure(setup)
            phase = .ready
        } catch {
            phase = .unavailable(error.localizedDescription)
        }
    }

    func toggleRecording() async {
        switch phase {
        case .ready: await startRecording()
        case .recording: await stopRecording()
        default: break
        }
    }

    /// Stops any recording, then saves it to Photos.
    func stopRecording() async {
        guard phase == .recording else { return }
        phase = .saving
        let backgroundTask = BackgroundTask()
        defer {
            backgroundTask.end()
            smoothingProgress = nil
            // The screen stays on until here, because smoothing needs the app in front.
            UIApplication.shared.isIdleTimerDisabled = false
        }
        do {
            let finished = try await engine.stopRecording { [weak self] fraction in
                Task { @MainActor in self?.showSmoothing(fraction) }
            }
            if let finished {
                lastVideo = finished.url
                isLastVideoSaved = false
                await saveLastVideo()
                if finished.isMissingSmoothing, isLastVideoSaved {
                    message = "Saved to Photos, but with repeated frames: smoothing failed."
                }
            }
        } catch {
            message = error.localizedDescription
        }
        phase = .ready
    }

    func saveLastVideo() async {
        guard let lastVideo, !isLastVideoSaved else { return }
        do {
            try await PHPhotoLibrary.saveVideo(at: lastVideo)
            isLastVideoSaved = true
            message = "Saved to Photos"
        } catch {
            message = "Not saved to Photos. \(error.localizedDescription)"
        }
    }

    /// Updates the recording clock until the calling task is cancelled.
    func trackProgress() async {
        guard phase == .recording else { return }
        let start = ContinuousClock.now
        while !Task.isCancelled, phase == .recording {
            elapsed = (ContinuousClock.now - start) / .seconds(1)
            outputDuration = await engine.outputDuration
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private func startRecording() async {
        // A video already in Photos no longer needs its local copy.
        if let lastVideo, isLastVideoSaved {
            try? FileManager.default.removeItem(at: lastVideo)
        }
        lastVideo = nil
        message = nil
        elapsed = 0
        outputDuration = 0
        let name = "RelativeVideo-\(UUID().uuidString).mov"
        do {
            try await engine.startRecording(
                to: .documentsDirectory.appending(path: name),
                rotationDegrees: captureRotationDegrees()
            )
            phase = .recording
            UIApplication.shared.isIdleTimerDisabled = true
        } catch {
            message = error.localizedDescription
        }
    }

    private func showSmoothing(_ fraction: Double) {
        guard phase == .saving else { return }
        smoothingProgress = fraction
    }

    private func recordingFailed(_ reason: String) {
        UIApplication.shared.isIdleTimerDisabled = false
        phase = .ready
        message = reason
    }
}
