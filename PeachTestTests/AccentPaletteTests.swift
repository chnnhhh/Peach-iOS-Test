import XCTest
@testable import PeachTestCore

final class AccentPaletteTests: XCTestCase {
    func testPresetsContainTwentyUniquePalettesWithCoralDefault() {
        XCTAssertEqual(PeachAccentPalette.presets.count, 20)
        XCTAssertEqual(Set(PeachAccentPalette.presets.map(\.id)).count, 20)
        XCTAssertEqual(Set(PeachAccentPalette.presets.map(\.name)).count, 20)
        XCTAssertEqual(PeachAccentPalette.default.id, PeachAccentPalette.defaultID)
        XCTAssertEqual(PeachAccentPalette.default.id, "coral")
    }

    func testResolveFallsBackToDefaultForUnknownOrNil() {
        XCTAssertEqual(PeachAccentPalette.resolve(nil).id, "coral")
        XCTAssertEqual(PeachAccentPalette.resolve("does-not-exist").id, "coral")
        XCTAssertEqual(PeachAccentPalette.resolve("emerald").name, "翡翠绿")
        XCTAssertEqual(PeachAccentPalette.resolve("pearl").id, "pearl")
    }

    func testAllPresetsHaveValidChannelsAndReadableContrast() {
        for palette in PeachAccentPalette.presets {
            for tone in [palette.rgb, palette.softRGB, palette.deepRGB] {
                XCTAssertGreaterThanOrEqual(tone.red, 0)
                XCTAssertLessThanOrEqual(tone.red, 1)
                XCTAssertGreaterThanOrEqual(tone.green, 0)
                XCTAssertLessThanOrEqual(tone.green, 1)
                XCTAssertGreaterThanOrEqual(tone.blue, 0)
                XCTAssertLessThanOrEqual(tone.blue, 1)
            }
            XCTAssertTrue(palette.usesDarkForeground, "Expected \(palette.id) to support crisp dark text")
            XCTAssertGreaterThan(palette.softRGB.luminance, palette.deepRGB.luminance,
                                 "Expected \(palette.id) soft track to be lighter than filled progress")
        }
    }
}
