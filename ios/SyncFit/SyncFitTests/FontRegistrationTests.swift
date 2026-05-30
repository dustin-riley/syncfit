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

    /// Guards weight grouping: requesting a specific weight from a family must
    /// resolve to a face with that weight, not silently fall back. Catches the
    /// "separate family per weight" registration bug.
    func testMonoWeightsResolve() {
        // The four faces must all be members of the JetBrains Mono family.
        let members = UIFont.fontNames(forFamilyName: DRFont.mono)
        XCTAssertTrue(members.contains { $0.localizedCaseInsensitiveContains("Medium") },
                      "JetBrains Mono Medium face not registered under the family: \(members)")
        XCTAssertTrue(members.contains { $0.localizedCaseInsensitiveContains("SemiBold") },
                      "JetBrains Mono SemiBold face not registered under the family: \(members)")
    }

    func testOutfitWeightsResolve() {
        let members = UIFont.fontNames(forFamilyName: DRFont.display)
        XCTAssertTrue(members.contains { $0.localizedCaseInsensitiveContains("SemiBold") },
                      "Outfit SemiBold face not registered under the family: \(members)")
        XCTAssertTrue(members.contains { $0.localizedCaseInsensitiveContains("ExtraBold") },
                      "Outfit ExtraBold face (display heading) not registered: \(members)")
    }

    func testBodyWeightsResolve() {
        let members = UIFont.fontNames(forFamilyName: DRFont.body)
        XCTAssertTrue(members.contains { $0.localizedCaseInsensitiveContains("SemiBold") },
                      "DM Sans SemiBold face not registered under the family: \(members)")
    }
}
