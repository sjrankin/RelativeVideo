import Testing
@testable import RelativeVideo

struct TimeStretcherTests {
    private let rate = 48_000.0

    @Test(arguments: [8.0, 4, 2, 0.4, 1.0 / 15])
    func changesDurationButNotPitch(stretch: Double) {
        let input = [Float].sine(400, seconds: 4, rate: rate)
        var stretcher = TimeStretcher(stretch: stretch)
        var output: [Float] = []
        for start in stride(from: 0, to: input.count, by: 1024) {
            output += stretcher.process(Array(input[start..<min(start + 1024, input.count)]))
        }
        output += stretcher.finish()

        #expect(abs(Double(output.count) - Double(input.count) * stretch) <= 1024)
        #expect(abs(output.frequency(rate: rate) - 400) < 12)
    }
}
