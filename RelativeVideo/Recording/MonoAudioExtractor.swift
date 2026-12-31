import AVFoundation

/// Converts captured PCM audio of any layout to mono float samples at the same sample rate.
final class MonoAudioExtractor {
    private var converter: AVAudioConverter?

    func samples(from buffer: CMSampleBuffer) throws -> (samples: [Float], sampleRate: Double) {
        guard let description = buffer.formatDescription else {
            throw RecordingError.audioConversionFailed
        }
        let source = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(buffer.numSamples)
        guard let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: frames),
              let mono = AVAudioFormat(
                standardFormatWithSampleRate: source.sampleRate,
                channels: 1
              ),
              let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: frames)
        else { throw RecordingError.audioConversionFailed }

        input.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            buffer,
            at: 0,
            frameCount: Int32(frames),
            into: input.mutableAudioBufferList
        )
        guard status == noErr else { throw RecordingError.audioConversionFailed }

        if converter?.inputFormat != source {
            converter = AVAudioConverter(from: source, to: mono)
            converter?.downmix = source.channelCount > 1
        }
        guard let converter else { throw RecordingError.audioConversionFailed }
        try converter.convert(to: output, from: input)

        guard let channel = output.floatChannelData?[0] else {
            throw RecordingError.audioConversionFailed
        }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        return (samples, source.sampleRate)
    }
}
