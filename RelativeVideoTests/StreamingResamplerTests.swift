import Testing
@testable import RelativeVideo

struct StreamingResamplerTests {
    private let rate = 48_000.0

    private func resample(_ input: [Float], timeScale: Double, chunk: Int = 1024) -> [Float] {
        var resampler = StreamingResampler(timeScale: timeScale)
        var output: [Float] = []
        for start in stride(from: 0, to: input.count, by: chunk) {
            output += resampler.process(Array(input[start..<min(start + chunk, input.count)]))
        }
        return output + resampler.finish()
    }

    @Test(arguments: [2.0, 4, 8, 16, 0.5, 0.2, 0.1, 1.0 / 15, 1.0 / 30])
    func durationFollowsTimeScale(timeScale: Double) {
        let output = resample(.sine(400, seconds: 1, rate: rate), timeScale: timeScale)
        #expect(abs(Double(output.count) - rate * timeScale) <= 1)
    }

    @Test(arguments: [2.0, 4, 8, 16, 0.5, 0.2, 0.1])
    func pitchMovesOppositeToDuration(timeScale: Double) {
        let output = resample(.sine(400, seconds: 2, rate: rate), timeScale: timeScale)
        let expected = 400 / timeScale
        #expect(abs(output.frequency(rate: rate) - expected) < expected * 0.02)
        #expect(abs(output.peak - 0.5) < 0.03)
    }

    @Test func chunkSizeDoesNotChangeTheResult() {
        let input = [Float].sine(700, seconds: 0.25, rate: rate)
        let whole = resample(input, timeScale: 4, chunk: input.count)
        #expect(resample(input, timeScale: 4, chunk: 113) == whole)
    }

    /// Tests are debug builds, which is where slow code here once stalled the camera.
    @Test(arguments: [16.0, 1.0 / 30])
    func runsFarFasterThanRealTime(timeScale: Double) {
        let input = [Float].sine(400, seconds: 1, rate: rate)
        let taken = ContinuousClock().measure {
            _ = resample(input, timeScale: timeScale)
        }
        #expect(taken < .milliseconds(500))
    }

    @Test func soundAboveHearingIsFilteredNotAliased() {
        // 2 kHz at 30 times speed would be 60 kHz.
        let output = resample(.sine(2_000, seconds: 2, rate: rate), timeScale: 1.0 / 30)
        #expect(output.peak < 0.02)
    }
}
