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

    @Test func boostIsOffByDefaultAndRemembered() throws {
        let defaults = try makeDefaults()
        let model = CameraViewModel(defaults: defaults)
        #expect(!model.boostsSound)
        model.boostsSound = true
        #expect(CameraViewModel(defaults: defaults).boostsSound)
    }

    @Test func savedMessagesGoAwayButProblemsStay() {
        #expect(CameraViewModel.displayTime(of: CameraViewModel.savedMessage) == .seconds(3))
        #expect(CameraViewModel.displayTime(of: "Not saved to Photos.") == nil)
    }
}
