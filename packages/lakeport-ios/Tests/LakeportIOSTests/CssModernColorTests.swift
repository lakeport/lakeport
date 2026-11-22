import XCTest
@testable import LakeportIOS

final class CssModernColorTests: XCTestCase {
    func testModernColorConversionsAndPolarMix() {
        let vectors: [(String, UInt32)] = [
            ("oklch(62.3% .214 259.815)", 0xff2b7fff),
            ("oklab(.6279553606 .2248630611 .1258462985 / 50%)", 0x80ff0000),
            ("lab(54.29054295% 80.80492033 69.89098826)", 0xffff0000),
            ("lch(54.29054295 106.837191 40.852613deg)", 0xffff0000),
            ("color(display-p3 1 .5 0)", 0xffff7600),
            ("color(srgb-linear .21404114 0 1 / 25%)", 0x408000ff),
            ("color-mix(in srgb, red, transparent)", 0x80ff0000),
            ("color-mix(in srgb, red 20%, blue 20%)", 0x66800080),
            ("color-mix(in srgb-linear, black, white)", 0xffbcbcbc),
            ("color-mix(in oklab, red, blue)", 0xff8c53a2),
            ("color-mix(in oklch, red, blue)", 0xffba00c2),
            ("color-mix(in oklch longer hue, red, blue)", 0xff009300),
        ]
        for (css, expected) in vectors {
            let parsed = CssColor.parse(css)
            XCTAssertGreaterThanOrEqual(parsed, 0, css)
            let actual = UInt32(truncatingIfNeeded: parsed)
            for channel in 0..<4 {
                XCTAssertLessThanOrEqual(abs(Int((actual >> (channel*8)) & 255) - Int((expected >> (channel*8)) & 255)), 1, css)
            }
        }
    }
    func testInvalidMixAndNestedBudget() {
        for css in [
            "lab(50% 0 0 0)",
            "color-mix(in srgb longer hue, red, blue)",
            "color-mix(in oklch sideways hue, red, blue)",
            "color-mix(in srgb, red -10%, blue)",
            "color-mix(in srgb, red 110%, blue)",
            "color-mix(in srgb, red 20% 30%, blue)",
            "color-mix(in srgb, red 0%, blue 0%)",
        ] { XCTAssertEqual(CssColor.parse(css), CssColor.INVALID, css) }
        var deep = "red"
        for _ in 0..<40 { deep = "color-mix(in srgb, \(deep), blue)" }
        XCTAssertEqual(CssColor.parse(deep), CssColor.INVALID)
    }
}
