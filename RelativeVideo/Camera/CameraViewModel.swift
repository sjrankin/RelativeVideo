import AVFoundation
import Observation
import Photos
import UIKit

/// State and actions of the camera screen.
@MainActor
@Observable
final class CameraViewModel {
    static let soundKey = "recordsSound"
    static let boostKey = "boostsSound"
    static let savedMessage = "Saved to Photos"
    static let savedWithoutSmoothingMessage =
        "Saved to Photos, but with repeated frames: interpolation failed."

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

    /// Keeps slowed or sped-up sound where it can be heard.
    var boostsSound: Bool {
        didSet { defaults.set(boostsSound, forKey: Self.boostKey) }
    }

    /// Shown briefly after a tap to focus.
    private(set) var focusMarker: FocusMarker?

    /// Turns a point in the preview into the camera's 0 to 1 coordinates; supplied by the preview.
    var devicePoint: (CGPoint) -> CGPoint? = { _ in nil }

    /// Clockwise degrees that make a recording upright; supplied by the preview.
    var captureRotationDegrees: () -> Double = { 90 }

    let engine = CaptureEngine()

    /// Held only while a video is being saved with the app in the background.
    private var backgroundTask: BackgroundTask?
    private var chosenFactors: [CaptureMode: Int] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recordsSound = defaults.object(forKey: Self.soundKey) as? Bool ?? true
        boostsSound = defaults.bool(forKey: Self.boostKey)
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

    func setBoostsSound(_ newValue: Bool) async {
        guard !isBusy else { return }
        boostsSound = newValue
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
                includesAudio: includesAudio,
                boostsAudio: boostsSound
            )
            cameraID = try await engine.configure(setup)
            phase = .ready
        } catch {
            phase = .unavailable(error.localizedDescription)
        }
    }

    /// Focuses where the preview was tapped, before or during a recording.
    func focus(at location: CGPoint) async {
        guard phase == .ready || phase == .recording,
              let point = devicePoint(location), point.isInPicture,
              await engine.focus(at: point)
        else { return }
        focusMarker = FocusMarker(location: location)
    }

    func hideFocusMarker() {
        focusMarker = nil
    }

    /// Lets go of a tapped focus when the view changes, but holds it through a recording.
    func subjectAreaChanged() async {
        guard phase == .ready else { return }
        await engine.focusAutomatically()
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
        defer {
            endBackgroundTask()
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
                    message = Self.savedWithoutSmoothingMessage
                }
            }
        } catch {
            message = error.localizedDescription
        }
        phase = .ready
    }

    /// Saves any recording in progress, asking for time to finish it.
    func enteredBackground() async {
        if phase == .recording || phase == .saving {
            backgroundTask = backgroundTask ?? BackgroundTask()
        }
        await stopRecording()
        // The system may shut down an idle writer in the background.
        await engine.discardPreparedRecorder()
    }

    func becameActive() async {
        endBackgroundTask()
        switch phase {
        case .unavailable:
            // Access may have been allowed in Settings.
            await configure()
        case .ready:
            await engine.discardPreparedRecorder()
            await engine.prepareRecorder()
        default:
            break
        }
    }

    private func endBackgroundTask() {
        backgroundTask?.end()
        backgroundTask = nil
    }

    func saveLastVideo() async {
        guard let lastVideo, !isLastVideoSaved else { return }
        do {
            try await PHPhotoLibrary.saveVideo(at: lastVideo)
            isLastVideoSaved = true
            message = Self.savedMessage
        } catch {
            message = "Not saved to Photos. \(error.localizedDescription)"
        }
    }

    /// How long a message stays up. `nil` for a problem, which stays until something replaces it.
    static func displayTime(of message: String) -> Duration? {
        switch message {
        case savedMessage: .seconds(3)
        case savedWithoutSmoothingMessage: .seconds(6)
        default: nil
        }
    }

    /// Removes a message that has had its time, unless the calling task is cancelled first.
    func expireMessage() async {
        guard let shown = message, let time = Self.displayTime(of: shown),
              (try? await Task.sleep(for: time)) != nil,
              message == shown
        else { return }
        message = nil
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
        do {
            try await engine.startRecording(rotationDegrees: captureRotationDegrees())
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
