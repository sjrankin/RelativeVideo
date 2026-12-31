import AVFoundation

/// Records captured video frames and audio, then combines them into a retimed movie file.
///
/// Video is first encoded with its frames spaced as they were captured, because encoders keep up
/// with a fast camera only when the timestamps say the frames are that close together. The
/// timestamps are stretched to the playback rate afterwards, without encoding the video again.
/// Audio is retimed as it arrives and kept in its own file until then.
///
/// Not thread safe: the owner must call it from a single isolation domain.
final class MovieRecorder {
    let url: URL

    private let videoURL: URL
    private let audioURL: URL
    private let videoWriter: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioWriter: AVAssetWriter?
    private let audioInput: AVAssetWriterInput?
    private let audioRetimer: AudioRetimer?
    /// Frame slots per second in the intermediate video file.
    private let intermediateFrameRate: Int
    private var frameRetimer: FrameRetimer
    private var startTime: CMTime?
    /// Audio that arrived before the first video frame.
    private var earlyAudio: [CMSampleBuffer] = []
    /// Retimed audio waiting for the writer to accept it.
    private var pendingAudio: [CMSampleBuffer] = []

    /// Duration of the saved video so far, in seconds.
    var outputDuration: Double {
        Double(frameRetimer.lastFrameIndex + 1) / Double(frameRetimer.frameRate)
    }

    /// Whether a video frame appended now would be encoded rather than left out.
    var isReadyForVideo: Bool {
        videoInput.isReadyForMoreMediaData
    }

    init(
        url: URL,
        width: Int,
        height: Int,
        rotationDegrees: Double,
        timeScale: Double,
        captureFrameRate: Int,
        includesAudio: Bool
    ) throws {
        self.url = url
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
        videoInput.transform = CGAffineTransform(rotationAngle: rotationDegrees * .pi / 180)
        guard videoWriter.canAdd(videoInput) else { throw RecordingError.cannotConfigureWriter }
        videoWriter.add(videoInput)

        if includesAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000
            ]
            let writer = try AVAssetWriter(outputURL: audioURL, fileType: .m4a)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw RecordingError.cannotConfigureWriter }
            writer.add(input)
            audioWriter = writer
            audioInput = input
            audioRetimer = AudioRetimer(timeScale: timeScale)
        } else {
            audioWriter = nil
            audioInput = nil
            audioRetimer = nil
        }

        for writer in [videoWriter, audioWriter].compactMap(\.self) {
            guard writer.startWriting() else { throw RecordingError.failure(of: writer) }
            writer.startSession(atSourceTime: .zero)
        }
    }

    func appendVideo(_ buffer: CMSampleBuffer) throws {
        try checkWriters()
        let start = startTime ?? buffer.presentationTimeStamp
        let isFirstFrame = startTime == nil
        startTime = start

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
            let waiting = earlyAudio
            earlyAudio = []
            for audio in waiting {
                try appendAudio(audio)
            }
        }
        try drainAudio()
    }

    func appendAudio(_ buffer: CMSampleBuffer) throws {
        guard let audioRetimer else { return }
        try checkWriters()
        guard let startTime else {
            earlyAudio = Array((earlyAudio + [buffer]).suffix(20))
            return
        }
        if let retimed = try audioRetimer.retime(buffer, start: startTime) {
            pendingAudio.append(retimed)
        }
        try drainAudio()
    }

    /// Completes the file and returns its location.
    func finish() async throws -> URL {
        defer { removeIntermediates() }
        guard frameRetimer.lastFrameIndex >= 0 else {
            cancel()
            throw RecordingError.noFrames
        }
        try checkWriters()
        videoInput.markAsFinished()
        await videoWriter.finishWriting()
        guard videoWriter.status == .completed else {
            throw RecordingError.failure(of: videoWriter)
        }

        var hasAudio = false
        if let audioWriter, let audioInput, let audioRetimer {
            if let tail = try audioRetimer.finish() {
                pendingAudio.append(tail)
            }
            while !pendingAudio.isEmpty {
                try checkWriters()
                try drainAudio()
                if !pendingAudio.isEmpty {
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            audioInput.markAsFinished()
            await audioWriter.finishWriting()
            guard audioWriter.status == .completed else {
                throw RecordingError.failure(of: audioWriter)
            }
            hasAudio = true
        }

        let remuxer = MovieRemuxer(
            videoURL: videoURL,
            audioURL: hasAudio ? audioURL : nil,
            videoStretch: CMTimeMake(
                value: Int64(intermediateFrameRate),
                timescale: Int32(frameRetimer.frameRate)
            ),
            duration: CMTime(
                value: CMTimeValue(frameRetimer.lastFrameIndex + 1),
                timescale: CMTimeScale(frameRetimer.frameRate)
            )
        )
        try await remuxer.write(to: url)
        return url
    }

    func cancel() {
        let writers = [videoWriter, audioWriter].compactMap(\.self)
        for writer in writers where writer.status == .writing {
            writer.cancelWriting()
        }
        removeIntermediates()
    }

    private func removeIntermediates() {
        try? FileManager.default.removeItem(at: videoURL)
        try? FileManager.default.removeItem(at: audioURL)
    }

    private func drainAudio() throws {
        guard let audioWriter, let audioInput else { return }
        while let next = pendingAudio.first, audioInput.isReadyForMoreMediaData {
            guard audioInput.append(next) else { throw RecordingError.failure(of: audioWriter) }
            pendingAudio.removeFirst()
        }
    }

    private func checkWriters() throws {
        for writer in [videoWriter, audioWriter].compactMap(\.self) where writer.status == .failed {
            throw RecordingError.failure(of: writer)
        }
    }
}
