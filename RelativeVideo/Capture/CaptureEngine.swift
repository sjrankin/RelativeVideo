import AVFoundation
import OSLog

/// Owns the capture session and the recorder. All of its work runs on one serial queue, which is
/// also the queue AVFoundation delivers sample buffers on.
actor CaptureEngine: NSObject {
    /// Safe to hand to a preview layer; all configuration happens inside this actor.
    nonisolated(unsafe) let session = AVCaptureSession()

    private let queue = DispatchSerialQueue(label: "RelativeVideo.capture")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var recorder: MovieRecorder?
    /// Created ahead of time, because doing it when recording starts stalls the camera.
    private var preparedRecorder: MovieRecorder?
    private var diagnostics = RecordingDiagnostics()
    private let logger = Logger(subsystem: "RelativeVideo", category: "capture")
    private var setup: CameraSetup?
    private var failureHandler: (@Sendable (String) -> Void)?

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// Seconds of finished video recorded so far.
    var outputDuration: Double {
        recorder?.outputDuration ?? 0
    }

    func setFailureHandler(_ handler: @escaping @Sendable (String) -> Void) {
        failureHandler = handler
    }

    func hasCamera(position: AVCaptureDevice.Position) -> Bool {
        camera(at: position) != nil
    }

    /// The speed levels each mode supports on the camera at `position`.
    func supportedFactors(position: AVCaptureDevice.Position) -> [CaptureMode: [Int]] {
        guard let device = camera(at: position) else { return [:] }
        var result: [CaptureMode: [Int]] = [:]
        for mode in CaptureMode.allCases {
            result[mode] = mode.factors.filter {
                device.videoFormat(for: mode.captureFrameRate(factor: $0)) != nil
            }
        }
        return result
    }

    /// Configures and starts the session. Returns the identifier of the camera in use.
    func configure(_ newSetup: CameraSetup) throws -> String {
        guard recorder == nil else { throw CameraError.cannotConfigure }
        guard let device = camera(at: newSetup.position) else { throw CameraError.noCamera }
        let frameRate = newSetup.mode.captureFrameRate(factor: newSetup.factor)
        guard let format = device.videoFormat(for: frameRate) else {
            throw CameraError.unsupportedSpeed
        }

        discardPreparedRecorder()
        // Rebuilding the session freezes the screen, so only do as much as has changed.
        if newSetup.needsNewFormat(after: setup) {
            let needsInputs = newSetup.needsNewInputs(after: setup)
            // Unknown until the changes below succeed.
            setup = nil
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            if needsInputs {
                try connect(device, includesAudio: newSetup.includesAudio)
            }
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeFormat = format
            let duration = CMTime(value: 1, timescale: CMTimeScale(frameRate))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            // A camera used before may still be holding a tapped focus.
            device.aim(at: .pictureCenter, focusMode: .continuousAutoFocus)
        }
        setup = newSetup
        if !session.isRunning {
            session.startRunning()
        }
        prepareRecorder()
        return device.uniqueID
    }

    /// Focuses and exposes on a tapped point, and holds that focus. Returns `false` if the camera
    /// cannot.
    func focus(at point: CGPoint) -> Bool {
        guard let device = videoDevice, (try? device.lockForConfiguration()) != nil else {
            return false
        }
        defer { device.unlockForConfiguration() }
        let isAimed = device.aim(at: point, focusMode: .autoFocus)
        // Reports when the view has changed enough to go back to automatic.
        device.isSubjectAreaChangeMonitoringEnabled = isAimed
        return isAimed
    }

    /// Undoes a tapped focus.
    func focusAutomatically() {
        guard let device = videoDevice, (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        device.aim(at: .pictureCenter, focusMode: .continuousAutoFocus)
        device.isSubjectAreaChangeMonitoringEnabled = false
    }

    private var videoDevice: AVCaptureDevice? {
        (session.inputs.first as? AVCaptureDeviceInput)?.device
    }

    /// Gets the next recording ready, so that starting it costs the camera nothing.
    func prepareRecorder() {
        guard recorder == nil, preparedRecorder == nil else { return }
        do {
            preparedRecorder = try makeRecorder()
        } catch {
            // Starting a recording tries again and reports the problem.
            logger.error("Could not prepare a recorder: \(error)")
        }
    }

    func discardPreparedRecorder() {
        preparedRecorder?.cancel()
        preparedRecorder = nil
    }

    func startRecording(rotationDegrees: Double) throws {
        let started = ContinuousClock.now
        let ready = preparedRecorder.flatMap { $0.isUsable ? $0 : nil }
        if ready == nil {
            discardPreparedRecorder()
        }
        let next = try ready ?? makeRecorder()
        preparedRecorder = nil
        next.rotationDegrees = rotationDegrees
        recorder = next
        diagnostics = RecordingDiagnostics()
        diagnostics.wasPrepared = ready != nil
        if let setup {
            // Named now, not when the recorder was prepared, so that the time is the recording's.
            let name = String.recordingName(
                mode: setup.mode,
                factor: setup.factor,
                date: .now
            )
            next.url = .documentsDirectory.appending(path: name)
            let rate = setup.mode.captureFrameRate(factor: setup.factor)
            let boost = setup.boostsAudio ? ", boosted" : ""
            diagnostics.settings = "\(setup.mode.title) \(setup.factor)× at \(rate) fps\(boost)"
        }
        diagnostics.startup = (ContinuousClock.now - started) / .seconds(1)
    }

    private func makeRecorder() throws -> MovieRecorder {
        guard let setup,
              let input = session.inputs.first as? AVCaptureDeviceInput
        else { throw CameraError.cannotConfigure }
        let size = input.device.activeFormat.formatDescription.dimensions
        // Only names the working files; `startRecording` names the video.
        let name = "RelativeVideo-\(UUID().uuidString).mov"
        return try MovieRecorder(
            url: .documentsDirectory.appending(path: name),
            width: Int(size.width),
            height: Int(size.height),
            timeScale: setup.mode.timeScale(factor: setup.factor),
            captureFrameRate: setup.mode.captureFrameRate(factor: setup.factor),
            includesAudio: session.outputs.contains(audioOutput),
            boostsAudio: setup.boostsAudio
        )
    }

    private func connect(_ device: AVCaptureDevice, includesAudio: Bool) throws {
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }

        try add(AVCaptureDeviceInput(device: device))
        // If recording ever falls behind, lose frames rather than stall the camera.
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        try add(videoOutput)

        if includesAudio, let microphone = AVCaptureDevice.default(for: .audio) {
            try add(AVCaptureDeviceInput(device: microphone))
            audioOutput.setSampleBufferDelegate(self, queue: queue)
            try add(audioOutput)
        }
    }

    func stopRecording(
        smoothingProgress: @Sendable (Double) -> Void
    ) async throws -> FinishedRecording? {
        guard let finished = recorder else { return nil }
        // Cleared first so that no more buffers reach it while it finishes.
        recorder = nil
        diagnostics.encoderSkippedFrames = finished.skippedFrames
        diagnostics.soundPieces = finished.soundPieces
        diagnostics.soundPeak = finished.soundPeak
        logger.notice("\(self.diagnostics.summary, privacy: .public)")
        defer { prepareRecorder() }
        return try await finished.finish(smoothingProgress: smoothingProgress)
    }

    private func camera(at position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    private func add(_ input: AVCaptureInput) throws {
        guard session.canAddInput(input) else { throw CameraError.cannotConfigure }
        session.addInput(input)
    }

    private func add(_ output: AVCaptureOutput) throws {
        guard session.canAddOutput(output) else { throw CameraError.cannotConfigure }
        session.addOutput(output)
    }

    private func noteDroppedFrame(reason: String) {
        if recorder != nil {
            diagnostics.dropped(reason: reason)
        }
    }

    private func handle(_ buffer: CMSampleBuffer, isVideo: Bool) {
        guard let recorder else { return }
        do {
            if isVideo {
                let started = ContinuousClock.now
                try recorder.appendVideo(buffer)
                diagnostics.appended(
                    timestamp: buffer.presentationTimeStamp.seconds,
                    duration: (ContinuousClock.now - started) / .seconds(1)
                )
            } else {
                let started = ContinuousClock.now
                try recorder.appendAudio(buffer)
                diagnostics.appendedAudio(duration: (ContinuousClock.now - started) / .seconds(1))
            }
        } catch {
            self.recorder = nil
            recorder.cancel()
            failureHandler?(error.localizedDescription)
        }
    }
}

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate,
                         AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        nonisolated(unsafe) let buffer = sampleBuffer
        let isVideo = output is AVCaptureVideoDataOutput
        // Delivered on `queue`, which is this actor's executor.
        assumeIsolated { engine in
            engine.handle(buffer, isVideo: isVideo)
        }
    }

    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didDrop sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard output is AVCaptureVideoDataOutput else { return }
        let attachment = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_DroppedFrameReason,
            attachmentModeOut: nil
        )
        let reason = attachment as? String ?? "unknown"
        assumeIsolated { engine in
            engine.noteDroppedFrame(reason: reason)
        }
    }
}
