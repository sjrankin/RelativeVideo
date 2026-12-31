import Foundation

enum PhotoSaveError: LocalizedError {
    case accessDenied

    var errorDescription: String? {
        "Allow RelativeVideo to add to Photos in Settings, then try again."
    }
}
