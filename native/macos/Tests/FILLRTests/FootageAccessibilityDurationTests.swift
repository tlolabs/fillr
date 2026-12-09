import Foundation
import XCTest
@testable import FILLR

final class FootageAccessibilityDurationTests: XCTestCase {
    func testFullUnitsPreserveVisualTimeRounding() {
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(elapsedDurationAccessibilityText(0, locale: locale), "0 seconds")
        XCTAssertEqual(elapsedDurationAccessibilityText(1, locale: locale), "1 second")
        XCTAssertEqual(elapsedDurationAccessibilityText(59_001, locale: locale), "1 minute")
        XCTAssertEqual(elapsedDurationAccessibilityText(61_000, locale: locale), "1 minute, 1 second")
        XCTAssertEqual(elapsedDurationAccessibilityText(3_600_000, locale: locale), "1 hour")
        XCTAssertEqual(clockText(59_001), "1:00")
        XCTAssertEqual(clockText(61_000), "1:01")
    }

    func testUsesCallerLocaleForUnitWords() {
        let value = elapsedDurationAccessibilityText(62_000, locale: Locale(identifier: "fr_FR"))
        XCTAssertTrue(value.contains("minute"))
        XCTAssertTrue(value.contains("secondes"))
    }
}
