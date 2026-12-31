import Accelerate
import AVFoundation
import OSLog

/// Records captured video frames and audio, then combines them into a retimed movie file.
///
/// Video is first encoded with its frames spaced as they were captured, because encoders keep up
/// with a fast camera only when the timestamps say the frames are that close together. The
/// timestamps are stretched to the playback rate afterwards, without encoding the video again.
/// Audio is retimed as it arrives, on its own actor, and kept in its own file until then.
///
/// Not thread safe: the owner must call it from a single isolation domain.
final class MovieRecorder {
    /// Where the finished video goes. May be set any time before `finish`.
    var url: URL
    /// Clockwise degrees that make the video upright. May be set any time before `finish`.
    var rotationDegrees = 0.0

    private let videoURL: URL
    private let audioURL: URL
    private let videoWriter: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audio: AudioPipeline?
    private let extractor = MonoAudioExtractor()
    private let captureFrameRate: Int
    /// Frame slots per second in the intermediate video file.
    private let intermediateFrameRate: Int
    private var frameRetimer: FrameRetimer
    private var startTime: CMTime?
    /// Sound that arrived before the first video frame.
    private var earlyAudio: [AudioChunk] = []

    /// Frames left out because the encoder was not ready for them.
    private(set) var skippedFrames = 0

    /// Pieces of sound received from the microphone, and the loudest sample among them,
    /// where 1 is full scale.
    private(set) var soundPieces = 0
    private(set) var soundPeak: Float = 0

    /// Duration of the saved video so far, in seconds.
    var outputDuration: Double {
        Double(frameRetimer.lastFrameIndex + 1) / Double(frameRetimer.frameRate)
    }

    /// Whether a video frame appended now would be encoded rather than left out.
    var isReadyForVideo: Bool {
        videoInput.isReadyForMoreMediaData
    }

    /// Whether the video can still be written. The system may shut down a writer that was
    /// created long before it is used.
    var isUsable: Bool {
        videoWriter.status == .writing
    }

    init(
        url: URL,
        width: Int,
        height: Int,
        timeScale: Double,
        captureFrameRate: Int,
        includesAudio: Bool,
        boostsAudio: Bool = false
    ) throws {
        self.url = url
        self.captureFrameRate = captureFrameRate
        // Slow motion slots are as far apart as the output slots are in real time, which is
        // closer than the camera delivers frames when a frame has to be shown more than once.
        intermediateFrameRate = CaptureMode.playbackFrameRate * max(1, Int(timeScale.rounded()))
        frameRetimer = FrameRetimer(timeScale: timeScale)
        let name = url.deletingPathExtension().lastPathComponent
        videoURL = .temporaryDirectory.appending(path: "\(name)-video.mov")
        audioURL = .temporaryDirectory.appending(path: "\(name)-audio.m4a")

        videoWriter = try AVAssetWriter(outputURL: videoURL, fileType: .mov)
        // The bit rate is per second of the closely spaced file, so that the saved video ends
        // up with the same quality at every speed.
        let bitRate = width * height * 5 * captureFrameRate / CaptureMode.playbackFrameRate
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: captureFrameRate,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        guard videoWriter.canAdd(videoInput) else { throw RecordingError.cannotConfigureWriter }
        videoWriter.add(videoInput)

        audio = includesAudio
            ? try AudioPipeline(url: audioURL, timeScale: timeScale, isBoosted: boostsAudio)
            : nil

        guard videoWriter.startWriting() else {
            throw RecordingError.failure(of: videoWriter)
        }
        videoWriter.startSession(atSourceTime: .zero)
    }

    func appendVideo(_ buffer: CMSampleBuffer) throws {
        try checkWriter()
        let start = startTime ?? buffer.presentationTimeStamp
        let isFirstFrame = startTime == nil
        startTime = start

        if !videoInput.isReadyForMoreMediaData {
            skippedFrames += 1
        }
        var retimer = frameRetimer
        let elapsed = (buffer.presentationTimeStamp - start).seconds
        // A frame the encoder cannot take yet is left out without claiming its slot.
        if videoInput.isReadyForMoreMediaData,
           let index = retimer.frameIndex(forElapsed: elapsed) {
            let rate = CMTimeScale(intermediateFrameRate)
            let timing = CMSampleTimingInfo(
                duration: CMTime(value: 1, timescale: rate),
                presentationTimeStamp: CMTime(value: CMTimeValue(index), timescale: rate),
                decodeTimeStamp: .invalid
            )
            let retimed = try CMSampleBuffer(copying: buffer, withNewTiming: [timing])
            guard videoInput.append(retimed) else {
                throw RecordingError.failure(of: videoWriter)
            }
            frameRetimer = retimer
        }

        if isFirstFrame {
            for chunk in earlyAudio {
                audio?.append(chunk, start: start)
            }
            earlyAudio = []
        }
    }

    func appendAudio(_ buffer: CMSampleBuffer) throws {
        guard let audio else { return }
        let (samples, sampleRate) = try extractor.samples(from: buffer)
        soundPieces += 1
        soundPeak = max(soundPeak, vDSP.maximumMagnitude(samples))
        let chunk = AudioChunk(
            samples: samples,
            sampleRate: sampleRate,
            time: buffer.presentationTimeStamp
        )
        if let startTime {
            audio.append(chunk, start: startTime)
        } else {
            earlyAudio = Array((earlyAudio + [chunk]).suffix(20))
        }
    }

    /// Completes the file.
    /// - Parameter smoothingProgress: Called with the fraction done while in-between frames
    ///   are being made.
    func finish(
        smoothingProgress: @Sendable (Double) -> Void = { _ in }
    ) async throws -> FinishedRecording {
        defer { removeIntermediates() }
        guard frameRetimer.lastFrameIndex >= 0 else {
            cancel()
            throw RecordingError.noFrames
        }
        try checkWriter()
        videoInput.markAsFinished()
        await videoWriter.finishWriting()
        guard videoWriter.status == .completed else {
            throw RecordingError.failure(of: videoWriter)
        }

        let hasAudio = try await audio?.finish() ?? false

        // The camera could not deliver a frame for every output frame.
        let needsSmoothing = intermediateFrameRate > captureFrameRate
        var smoothedURL: URL?
        if needsSmoothing, FrameInterpolator.isSupported {
            smoothedURL = await smoothVideo(progress: smoothingProgress)
        }
        defer {
            if let smoothedURL {
                try? FileManager.default.removeItem(at: smoothedURL)
            }
        }

        let rate = CMTimeScale(frameRetimer.frameRate)
        let remuxer = MovieRemuxer(
            videoURL: smoothedURL ?? videoURL,
            audioURL: hasAudio ? audioURL : nil,
            // The smoothed video is already at the playback rate.
            videoStretch: smoothedURL == nil
                ? CMTime(value: CMTimeValue(intermediateFrameRate), timescale: rate)
                : CMTime(value: 1, timescale: 1),
            transform: CGAffineTransform(rotationAngle: rotationDegrees * .pi / 180),
            duration: CMTime(
                value: CMTimeValue(frameRetimer.lastFrameIndex + 1),
                timescale: rate
            )
        )
        try await remuxer.write(to: url)
        return FinishedRecording(
            url: url,
            isMissingSmoothing: needsSmoothing && smoothedURL == nil
        )
    }

    /// Returns `nil` on failure, so that the recording is still saved, only less smooth.
    private func smoothVideo(progress: @Sendable (Double) -> Void) async -> URL? {
        let output = videoURL.deletingPathExtension().appendingPathExtension("smooth.mov")
        let interpolator = FrameInterpolator(
            sourceURL: videoURL,
            outputURL: output,
            sourceSlotRate: intermediateFrameRate
        )
        do {
            try await interpolator.write(progress: progress)
            return output
        } catch {
            Logger().error("Smoothing failed: \(error)")
            try? FileManager.default.removeItem(at: output)
            return nil
        }
    }

    func cancel() {
        audio?.cancel()
        if videoWriter.status == .writing {
            videoWriter.cancelWriting()
        }
        removeIntermediates()
    }

    private func removeIntermediates() {
        try? FileManager.default.removeItem(at: videoURL)
        try? FileManager.default.removeItem(at: audioURL)
    }

    private func checkWriter() throws {
        if videoWriter.status == .failed {
            throw RecordingError.failure(of: videoWriter)
        }
    }
}
