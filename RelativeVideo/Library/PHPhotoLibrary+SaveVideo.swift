import Photos

extension PHPhotoLibrary {
    /// Adds the video at `url` to Photos, asking for add-only access if needed.
    nonisolated static func saveVideo(at url: URL) async throws {
        let status = await requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.accessDenied
        }
        try await shared().performChanges {
            _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
