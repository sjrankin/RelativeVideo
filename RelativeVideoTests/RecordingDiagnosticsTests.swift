import Testing
@testable import RelativeVideo

struct RecordingDiagnosticsTests {
    @Test func reportsDropsAndTheSlowestFrame() {
        var diagnostics = RecordingDiagnostics()
        diagnostics.appended(timestamp: 100, duration: 0.001)
        diagnostics.appended(timestamp: 100.5, duration: 0.2)
        diagnostics.dropped(reason: "FrameWasLate")
        diagnostics.appended(timestamp: 101, duration: 0.002)

        #expect(diagnostics.frames == 3)
        #expect(diagnostics.droppedFrames == 1)
        #expect(diagnostics.longestAppend == 0.2)
        #expect(diagnostics.longestAppendTime == 0.5)
        #expect(diagnostics.firstDropTime == 0.5)
        #expect(diagnostics.lastDropTime == 0.5)
        #expect(diagnostics.dropReasons == ["FrameWasLate": 1])
    }
}
