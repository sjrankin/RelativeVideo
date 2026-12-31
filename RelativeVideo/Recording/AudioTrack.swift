import AVFoundation

/// Retimes sound and writes it to its own file. Being a separate actor keeps that work, which
/// grows with the slow-motion factor, from delaying video frames.
actor AudioTrack {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private var retimer: AudioRetimer
    private var hasSound = false

    init(url: URL, timeScale: Double, isBoosted: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 96_000
        ])
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw RecordingError.cannotConfigureWriter }
        writer.add(input)
        guard writer.startWriting() else { throw RecordingError.failure(of: writer) }
        writer.startSession(atSourceTime: .zero)
        retimer = AudioRetimer(timeScale: timeScale, isBoosted: isBoosted)
    }

    func append(_ chunk: AudioChunk, start: CMTime) async throws {
        if let buffer = try retimer.retime(chunk, start: start) {
            try await write(buffer)
        }
    }

    /// Completes the file. Returns whether it holds any sound.
    func finish() async throws -> Bool {
        if let tail = try retimer.finish() {
            try await write(tail)
        }
        guard hasSound else {
            cancel()
            return false
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw RecordingError.failure(of: writer) }
        return true
    }

    func cancel() {
        if writer.status == .writing {
            writer.cancelWriting()
        }
    }

    private func write(_ buffer: CMSampleBuffer) async throws {
        while !input.isReadyForMoreMediaData, writer.status == .writing {
            try await Task.sleep(for: .milliseconds(5))
        }
        guard input.append(buffer) else { throw RecordingError.failure(of: writer) }
        hasSound = true
    }
}
