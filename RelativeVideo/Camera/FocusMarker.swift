import CoreGraphics
import Foundation

/// Where the preview was last tapped to focus. Each tap makes a new one.
struct FocusMarker: Identifiable, Equatable {
    let id = UUID()
    /// In the preview's coordinates.
    let location: CGPoint
}
