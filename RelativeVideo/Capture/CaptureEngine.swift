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
        session.beginConfiguration()
        do {
            defer { session.commitConfiguration() }
            session.inputs.forEach { session.removeInput($0) }
            session.outputs.forEach { session.removeOutput($0) }

            try add(AVCaptureDeviceInput(device: device))
            // If recording ever falls behind, lose frames rather than stall the camera.
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: queue)
            try add(videoOutput)

            if newSetup.includesAudio, let microphone = AVCaptureDevice.default(for: .audio) {
                try add(AVCaptureDeviceInput(device: microphone))
                audioOutput.setSampleBufferDelegate(self, queue: queue)
                try add(audioOutput)
            }

            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeFormat = format
            let duration = CMTime(value: 1, timescale: CMTimeScale(frameRate))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        }
        setup = newSetup
        if !session.isRunning {
            session.startRunning()
        }
        prepareRecorder()
        return device.uniqueID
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
        diagnostics.startup = (ContinuousClock.now - started) / .seconds(1)
    }

    private func makeRecorder() throws -> MovieRecorder {
        guard let setup,
              let input = session.inputs.first as? AVCaptureDeviceInput
        else { throw CameraError.cannotConfigure }
        let size = input.device.activeFormat.formatDescription.dimensions
        let name = "RelativeVideo-\(UUID().uuidString).mov"
        return try MovieRecorder(
            url: .documentsDirectory.appending(path: name),
            width: Int(size.width),
            height: Int(size.height),
            timeScale: setup.mode.timeScale(factor: setup.factor),
            captureFrameRate: setup.mode.captureFrameRate(factor: setup.factor),
            includesAudio: session.outputs.contains(audioOutput)
        )
    }

    func stopRecording(
        smoothingProgress: @Sendable (Double) -> Void
    ) async throws -> FinishedRecording? {
        guard let finished = recorder else { return nil }
        // Cleared first so that no more buffers reach it while it finishes.
        recorder = nil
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

    private func noteDroppedFrame() {
        if recorder != nil {
            diagnostics.dropped()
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
                try recorder.appendAudio(buffer)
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
        assumeIsolated { engine in
            engine.noteDroppedFrame()
        }
    }
}
