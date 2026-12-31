import CoreGraphics
import Testing
@testable import RelativeVideo

struct PicturePointTests {
    @Test(arguments: [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1)])
    func pointsOnThePictureCount(_ point: CGPoint) {
        #expect(point.isInPicture)
    }

    @Test(arguments: [CGPoint(x: -0.1, y: 0.5), CGPoint(x: 0.5, y: 1.1)])
    func pointsBesideThePictureDoNot(_ point: CGPoint) {
        #expect(!point.isInPicture)
    }
}
