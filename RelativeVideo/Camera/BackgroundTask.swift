import UIKit

/// Keeps the app running for a while after it is sent to the background, so that a video can
/// finish saving.
@MainActor
final class BackgroundTask {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init() {
        // Smoothing can outlast the time allowed; it then continues when the app returns.
        identifier = UIApplication.shared.beginBackgroundTask { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
