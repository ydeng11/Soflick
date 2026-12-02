import XCTest

final class AppBrandingTests: XCTestCase {
    func testSoflickBrandingKeepsTheExistingAppIdentity() throws {
        let bundle = Bundle.main
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Soflick",
                       "The home screen must show the chosen app name")
        XCTAssertEqual(bundle.bundleIdentifier, "com.ihelio.webosremote",
                       "Renaming must preserve access to existing pairing and favorites")
        let icons = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
        XCTAssertEqual(primary["CFBundleIconName"] as? String, "AppIcon",
                       "The built app must include the Soflick home screen icon")
    }
}
