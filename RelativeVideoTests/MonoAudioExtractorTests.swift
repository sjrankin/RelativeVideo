import AVFoundation
import Testing
@testable import RelativeVideo

struct MonoAudioExtractorTests {
    /// Microphones deliver 16-bit integers, not the floats the other tests use.
    @Test(arguments: [1, 2])
    func readsSixteenBitMicrophoneSound(channels: Int) throws {
        let tone = [Float].sine(400, seconds: 0.5, rate: 48_000)
        let interleaved = tone.flatMap { sample in
            Array(repeating: Int16(sample * 32_767), count: channels)
        }
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 48_000,
            channels: AVAudioChannelCount(channels),
            interleaved: true
        ))
        let block = try CMBlockBuffer(length: interleaved.count * 2)
        try interleaved.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        let buffer = try CMSampleBuffer(
            dataBuffer: block,
            formatDescription: format.formatDescription,
            numSamples: tone.count,
            presentationTimeStamp: .zero,
            packetDescriptions: []
        )

        let result = try MonoAudioExtractor().samples(from: buffer)

        #expect(result.sampleRate == 48_000)
        #expect(result.samples.count == tone.count)
        #expect(abs(result.samples.peak - 0.5) < 0.01)
        #expect(abs(result.samples.frequency(rate: 48_000) - 400) < 20)
    }
}
