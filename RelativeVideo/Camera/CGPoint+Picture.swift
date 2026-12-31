import CoreGraphics

extension CGPoint {
    /// The middle of the picture, in the camera's 0 to 1 coordinates.
    static let pictureCenter = CGPoint(x: 0.5, y: 0.5)

    /// Whether a point in the camera's 0 to 1 coordinates is on the picture, not beside it.
    var isInPicture: Bool {
        (0...1).contains(x) && (0...1).contains(y)
    }
}
