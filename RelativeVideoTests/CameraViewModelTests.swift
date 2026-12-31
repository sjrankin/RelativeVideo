import Foundation
import Testing
@testable import RelativeVideo

@MainActor
struct CameraViewModelTests {
    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: UUID().uuidString))
    }

    @Test func soundIsOnByDefault() throws {
        #expect(CameraViewModel(defaults: try makeDefaults()).recordsSound)
    }

    @Test func soundChoiceIsRemembered() throws {
        let defaults = try makeDefaults()
        CameraViewModel(defaults: defaults).recordsSound = false
        #expect(!CameraViewModel(defaults: defaults).recordsSound)
    }
}
