import AppKit
import Testing

@testable import Scadifier

@Suite(.quick)
struct AppAppearanceTests {
    @Test func systemFollowsTheOperatingSystem() {
        #expect(AppAppearance.system.nsAppearance == nil)
    }

    @Test func explicitChoicesMapToAppKitAppearances() {
        #expect(AppAppearance.light.nsAppearance?.name == .aqua)
        #expect(AppAppearance.dark.nsAppearance?.name == .darkAqua)
    }

    @Test(arguments: AppAppearance.allCases)
    func roundTripsThroughItsStoredValue(_ appearance: AppAppearance) {
        #expect(AppAppearance(rawValue: appearance.rawValue) == appearance)
    }
}
