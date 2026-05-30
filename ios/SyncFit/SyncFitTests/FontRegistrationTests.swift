import XCTest
import UIKit
@testable import SyncFit

/// Guards Defect A: the three DRFont families must be bundled + registered via
/// UIAppFonts, or every `.font(.custom(…))` silently falls back to the system
/// serif. Family-name strings must match Tokens.swift `DRFont`.
final class FontRegistrationTests: XCTestCase {
    func testDisplayFamilyResolves() {
        XCTAssertNotNil(UIFont(name: DRFont.display, size: 17), "Outfit not registered")
    }
    func testBodyFamilyResolves() {
        XCTAssertNotNil(UIFont(name: DRFont.body, size: 14), "DM Sans not registered")
    }
    func testMonoFamilyResolves() {
        XCTAssertNotNil(UIFont(name: DRFont.mono, size: 11), "JetBrains Mono not registered")
    }
}
