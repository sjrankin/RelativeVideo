import AVFoundation

extension RecordingError {
    static func failure(of writer: AVAssetWriter) -> RecordingError {
        .writerFailed(writer.error?.localizedDescription ?? "")
    }
}
