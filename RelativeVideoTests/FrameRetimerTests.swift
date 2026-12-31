import Testing
@testable import RelativeVideo

struct FrameRetimerTests {
    @Test func slowMotionKeepsEveryFrame() {
        var retimer = FrameRetimer(timeScale: 8)
        let indices = (0..<240).compactMap { retimer.frameIndex(forElapsed: Double($0) / 240) }
        #expect(indices == Array(0..<240))
    }

    @Test func timeLapseKeepsOneFrameInTen() {
        var retimer = FrameRetimer(timeScale: 0.1)
        let indices = (0..<300).compactMap { retimer.frameIndex(forElapsed: Double($0) / 30) }
        #expect(indices == Array(0...30))
    }

    @Test func droppedFramesLeaveAGapInsteadOfShiftingTime() {
        var retimer = FrameRetimer(timeScale: 4)
        #expect(retimer.frameIndex(forElapsed: 0) == 0)
        #expect(retimer.frameIndex(forElapsed: 3.0 / 120) == 3)
    }
}
