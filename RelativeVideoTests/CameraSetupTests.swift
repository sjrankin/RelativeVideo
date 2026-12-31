import Testing
@testable import RelativeVideo

struct CameraSetupTests {
    private let eightTimes = CameraSetup(
        position: .back,
        mode: .slowMotion,
        factor: 8,
        includesAudio: true
    )

    @Test func sameCameraRateLeavesTheSessionAlone() {
        var sixteenTimes = eightTimes
        sixteenTimes.factor = 16
        #expect(!sixteenTimes.needsNewFormat(after: eightTimes))
    }

    @Test func newCameraRateChangesOnlyTheFormat() {
        var fourTimes = eightTimes
        fourTimes.factor = 4
        #expect(fourTimes.needsNewFormat(after: eightTimes))
        #expect(!fourTimes.needsNewInputs(after: eightTimes))
    }

    @Test func changingSoundReconnects() {
        var silent = eightTimes
        silent.includesAudio = false
        #expect(silent.needsNewInputs(after: eightTimes))
        #expect(eightTimes.needsNewInputs(after: nil))
    }
}
