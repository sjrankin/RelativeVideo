import Foundation

extension String {
    /// The file name of a video, such as "RelativeVideo-4x-slow-2026-03-09_14-05-07.mov".
    static func recordingName(
        mode: CaptureMode,
        factor: Int,
        date: Date,
        timeZone: TimeZone = .current
    ) -> String {
        // Fixed digits and order whatever the region, and no colons, which file names avoid.
        let style = Date.VerbatimFormatStyle(
            format: """
                \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)_\
                \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\
                \(minute: .twoDigits)-\(second: .twoDigits)
                """,
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: timeZone,
            calendar: Calendar(identifier: .gregorian)
        )
        let direction = switch mode {
        case .slowMotion: "slow"
        case .timeLapse: "fast"
        }
        return "RelativeVideo-\(factor)x-\(direction)-\(date.formatted(style)).mov"
    }
}
