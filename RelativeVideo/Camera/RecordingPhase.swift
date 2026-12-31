import Foundation

enum RecordingPhase: Equatable {
    case preparing
    case ready
    case recording
    case saving
    case unavailable(String)
}
