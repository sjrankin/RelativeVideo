import Testing
@testable import RelativeVideo

struct CaptureModeTests {
    @Test(arguments: [(2, 60), (4, 120), (8, 240), (16, 240)])
    func slowMotionCapturesAsFastAsNeededUpToTheCameraLimit(factor: Int, rate: Int) {
        #expect(CaptureMode.slowMotion.captureFrameRate(factor: factor) == rate)
        #expect(CaptureMode.slowMotion.timeScale(factor: factor) == Double(factor))
    }

    @Test func timeLapseShortensTime() {
        #expect(CaptureMode.timeLapse.captureFrameRate(factor: 10) == 30)
        #expect(CaptureMode.timeLapse.timeScale(factor: 10) == 0.1)
    }

    @Test(arguments: CaptureMode.allCases)
    func defaultFactorIsOffered(mode: CaptureMode) {
        #expect(mode.factors.contains(mode.defaultFactor))
    }
}
