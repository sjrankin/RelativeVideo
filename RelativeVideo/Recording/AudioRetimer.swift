import AVFoundation

/// Turns captured sound into buffers on the timeline of the saved video, which starts at zero.
struct AudioRetimer {
    /// With boost on, the most the sound is slowed or sped up by resampling, which is what
    /// moves its pitch. One octave.
    static let boostedPitchRange = 0.5...2.0

    private var stretcher: TimeStretcher?
    private var leveler: AudioLeveler?
    private var resampler: StreamingResampler
    private var sampleRate = 0.0
    private var samplesWritten = 0
    private var isAligned = false

    /// - Parameters:
    ///   - timeScale: Output duration divided by input duration.
    ///   - isBoosted: Keeps the pitch within hearing and raises quiet sound.
    init(timeScale: Double, isBoosted: Bool = false) {
        let range = Self.boostedPitchRange
        let pitchScale = isBoosted
            ? min(max(timeScale, range.lowerBound), range.upperBound)
            : timeScale
        resampler = StreamingResampler(timeScale: pitchScale)
        if pitchScale != timeScale {
            stretcher = TimeStretcher(stretch: timeScale / pitchScale)
        }
        leveler = isBoosted ? AudioLeveler() : nil
    }

    /// - Parameters:
    ///   - chunk: Captured sound.
    ///   - start: Capture time of the first video frame.
    mutating func retime(_ chunk: AudioChunk, start: CMTime) throws -> CMSampleBuffer? {
        var samples = chunk.samples
        sampleRate = chunk.sampleRate
        if !isAligned {
            // Line the first sound up with the first video frame.
            let offset = Int(((chunk.time - start).seconds * sampleRate).rounded())
            if offset < 0 {
                guard samples.count > -offset else { return nil }
                samples.removeFirst(-offset)
            } else {
                samples.insert(contentsOf: repeatElement(0, count: offset), at: 0)
            }
            isAligned = true
        }
        var output = resampler.process(samples)
        if stretcher != nil {
            output = stretcher?.process(output) ?? []
        }
        return try makeBuffer(output)
    }

    /// The sound still held by the resampler.
    mutating func finish() throws -> CMSampleBuffer? {
        var output = resampler.finish()
        if stretcher != nil {
            output = (stretcher?.process(output) ?? []) + (stretcher?.finish() ?? [])
        }
        return try makeBuffer(output)
    }

    private mutating func makeBuffer(_ samples: [Float]) throws -> CMSampleBuffer? {
        guard !samples.isEmpty else { return nil }
        let samples = leveler?.process(samples) ?? samples
        let time = CMTime(value: CMTimeValue(samplesWritten), timescale: CMTimeScale(sampleRate))
        samplesWritten += samples.count
        return try .monoAudio(samples, sampleRate: sampleRate, presentationTime: time)
    }
}
