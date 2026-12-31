import AVFoundation

/// Turns captured audio buffers into buffers on the timeline of the saved video, which starts
/// at zero.
final class AudioRetimer {
    private let timeScale: Double
    private let extractor = MonoAudioExtractor()
    private var resampler: StreamingResampler
    private var sampleRate = 0.0
    private var samplesWritten = 0
    private var isAligned = false

    init(timeScale: Double) {
        self.timeScale = timeScale
        resampler = StreamingResampler(timeScale: timeScale)
    }

    /// - Parameters:
    ///   - buffer: Captured audio.
    ///   - start: Capture time of the first video frame.
    func retime(_ buffer: CMSampleBuffer, start: CMTime) throws -> CMSampleBuffer? {
        var (samples, rate) = try extractor.samples(from: buffer)
        sampleRate = rate
        if !isAligned {
            // Line the first audio up with the first video frame.
            let offset = Int(((buffer.presentationTimeStamp - start).seconds * rate).rounded())
            if offset < 0 {
                guard samples.count > -offset else { return nil }
                samples.removeFirst(-offset)
            } else {
                samples.insert(contentsOf: repeatElement(0, count: offset), at: 0)
            }
            isAligned = true
        }
        return try makeBuffer(resampler.process(samples))
    }

    /// The audio still held by the resampler.
    func finish() throws -> CMSampleBuffer? {
        try makeBuffer(resampler.finish())
    }

    private func makeBuffer(_ samples: [Float]) throws -> CMSampleBuffer? {
        guard !samples.isEmpty else { return nil }
        let time = CMTime(value: CMTimeValue(samplesWritten), timescale: CMTimeScale(sampleRate))
        samplesWritten += samples.count
        return try .monoAudio(samples, sampleRate: sampleRate, presentationTime: time)
    }
}
