import Testing
@testable import RelativeVideo

struct AudioLevelerTests {
    @Test func raisesQuietSound() {
        var leveler = AudioLeveler()
        let quiet = [Float].sine(400, seconds: 2, rate: 48_000).map { $0 * 0.1 }
        #expect(abs(leveler.process(quiet).peak - 0.4) < 0.02)
    }

    @Test func neverExceedsFullScale() {
        var leveler = AudioLeveler()
        let quiet = [Float](repeating: 0.01, count: 48_000)
        let loud = [Float](repeating: 0.9, count: 4_800)
        let output = leveler.process(quiet) + leveler.process(loud)
        #expect(output.allSatisfy { abs($0) <= 1 })
        #expect(abs((output.last ?? 0) - 0.7) < 0.01)
    }
}
