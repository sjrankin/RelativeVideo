import AVFoundation

extension CMSampleBuffer {
    /// Creates a mono, 32-bit float audio sample buffer.
    static func monoAudio(
        _ samples: [Float],
        sampleRate: Double,
        presentationTime: CMTime
    ) throws -> CMSampleBuffer {
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate,
            channels: 1
        ) else {
            throw RecordingError.audioConversionFailed
        }
        let block = try CMBlockBuffer(length: samples.count * MemoryLayout<Float>.stride)
        try samples.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        return try CMSampleBuffer(
            dataBuffer: block,
            formatDescription: format.formatDescription,
            numSamples: samples.count,
            presentationTimeStamp: presentationTime,
            packetDescriptions: []
        )
    }
}
