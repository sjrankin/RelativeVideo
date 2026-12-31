import Foundation
import Testing
@testable import RelativeVideo

struct RecordingNameTests {
    @Test(arguments: [(CaptureMode.slowMotion, "slow"), (.timeLapse, "fast")])
    func nameHasTheSpeedAndTheTimeToTheSecond(mode: CaptureMode, direction: String) {
        // 2026-03-09 14:05:07 UTC
        let date = Date(timeIntervalSince1970: 1_773_065_107)
        let name = String.recordingName(mode: mode, factor: 2, date: date, timeZone: .gmt)
        #expect(name == "RelativeVideo-2x-\(direction)-2026-03-09_14-05-07.mov")
    }
}
