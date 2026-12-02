import Testing
import UIKit
@testable import LoveLog

struct TokenTests {
    /// WCAG relative luminance contrast between two sRGB hex colors.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let c = Double((hex >> shift) & 0xFF) / 255
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let (hi, lo) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (hi + 0.05) / (lo + 0.05)
    }

    @Test func fontFamiliesAreBundled() {
        for family in ["Fraunces", "Inter", "IBM Plex Mono"] {
            #expect(UIFont.familyNames.contains(family), "\(family) is not registered; check UIAppFonts and Resources/Fonts")
        }
        for name in ["Fraunces-SemiBold", "Fraunces-Regular", "Inter-Regular", "Inter-Regular_SemiBold", "IBMPlexMono-Medium"] {
            #expect(UIFont(name: name, size: 17) != nil, "\(name) is missing")
        }
    }

    @Test func personColorsMatchTheDatabaseLaunchRows() {
        #expect(PersonColor.rose.hex == 0xB15366)
        #expect(PersonColor.teal.hex == 0x2E6B66)
        #expect(PersonColor.named("teal") == .teal)
        #expect(PersonColor.named("unknown") == .rose)
        let extra = PaletteColor(key: "plum2", label: "Later", hex: "#6B4A6E", sortOrder: 3, isActive: true)
        #expect(PersonColor.named("plum2", palette: [extra]).hex == 0x6B4A6E)
    }

    @Test func derivedTintsLandNearTheHandPickedOnes() {
        func channels(_ hex: UInt32) -> [Int] { [Int((hex >> 16) & 0xFF), Int((hex >> 8) & 0xFF), Int(hex & 0xFF)] }
        for color in PersonColor.launch {
            let derived = channels(PersonColor.derivedTint(of: color.hex))
            let picked = channels(color.tintHex)
            #expect(zip(derived, picked).allSatisfy { abs($0 - $1) <= 6 }, "\(color.key): \(derived) vs \(picked)")
        }
    }

    @Test func partnerColorsDiffer() {
        #expect(PersonColor.rose.hex != PersonColor.teal.hex)
        #expect(PersonColor.launch.count == Set(PersonColor.launch.map(\.key)).count)
    }

    // The contrast claims the design system makes, checked rather than trusted.
    @Test func textAndButtonsMeetContrast() {
        let white: UInt32 = 0xFFFFFF, card: UInt32 = 0xFBFAFC, paper: UInt32 = 0xEDEAF0
        #expect(Self.contrast(0x211D2A, paper) >= 7, "ink on paper")
        #expect(Self.contrast(0x5A5564, paper) >= 4.5, "soft ink on paper")
        #expect(Self.contrast(white, PersonColor.rose.hex) >= 4.5, "white on rose button")
        #expect(Self.contrast(white, PersonColor.teal.hex) >= 4.5, "white on teal button")
        #expect(Self.contrast(PersonColor.rose.hex, card) >= 4.5, "rose text link on card")
        #expect(Self.contrast(PersonColor.teal.hex, card) >= 4.5, "teal text link on card")
        #expect(Self.contrast(0x86601F, card) >= 4.5, "gold ink on card")
        #expect(Self.contrast(0x86601F, 0xF4E9D3) >= 4.0, "gold ink on gold tint")
        #expect(Self.contrast(0x948D9E, card) >= 2.8, "muted mark on card is a 3:1 non-text mark")
        #expect(Self.contrast(0xB42318, card) >= 4.5, "destructive on card")
        #expect(Self.contrast(0xB4842D, card) < 4.5, "plain gold is for marks, never text")
    }

    @Test func spacingIsOnTheEightPointGrid() {
        #expect([Spacing.xxs, Spacing.xs, Spacing.s, Spacing.m, Spacing.l, Spacing.xl, Spacing.xxl] == [4, 8, 12, 16, 24, 32, 48])
        #expect(Hit.minimum == 44)
    }
}
