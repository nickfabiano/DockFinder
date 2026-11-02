import XCTest
@testable import DockRider

/// App Store Connect refuses uploads, TestFlight ones too, whose privacy manifest is missing
/// or leaves out a "required reason" API the app uses.
final class PrivacyManifestTests: XCTestCase {
    func testManifestShipsInTheAppAndDeclaresUserDefaults() throws {
        let url = try XCTUnwrap(Bundle(for: RideSession.self).url(forResource: "PrivacyInfo", withExtension: "xcprivacy"),
                                "PrivacyInfo.xcprivacy isn't copied into the app")
        let manifest = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0, "the app collects no data")

        let apis = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let defaults = apis.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" }
        XCTAssertEqual(defaults?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["CA92.1"])
    }

    func testUploadsSkipTheEncryptionQuestion() {
        XCTAssertEqual(Bundle(for: RideSession.self).object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool, false)
    }
}
