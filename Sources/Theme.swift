import SwiftUI
import AppKit
import CoreText

enum Theme {
    static let bg = Color(red: 0.165, green: 0.145, blue: 0.133)        // #2A2522
    static let card = Color(red: 0.205, green: 0.183, blue: 0.168)
    static let track = Color(red: 0.235, green: 0.212, blue: 0.196)
    static let text = Color(red: 0.95, green: 0.93, blue: 0.90)
    static let secondary = Color(red: 0.62, green: 0.58, blue: 0.55)
    static let divider = Color.white.opacity(0.08)
    static let accent = Color(red: 0.89, green: 0.48, blue: 0.33)       // session orange
    static let amber = Color(red: 0.89, green: 0.65, blue: 0.29)
    static let red = Color(red: 0.88, green: 0.33, blue: 0.25)
    static let pill = Color(red: 0.33, green: 0.17, blue: 0.15)         // menu-bar pill brown

    // MARK: fonts — Anthropic Sans / Serif, the ones the Claude app uses.
    // Loaded at runtime from the installed Claude.app (nothing is copied); system fonts if it isn't there.

    private(set) static var hasClaudeFonts = false
    /// One family for the whole UI: Anthropic Serif (default, like Claude's replies) or Anthropic Sans.
    static var useSans = UserDefaults.standard.object(forKey: "fontSans") as? Bool ?? true   // Sans by default

    static func registerClaudeFonts() {
        let dir = URL(fileURLWithPath: "/Applications/Claude.app/Contents/Resources/fonts")
        for f in ["AnthropicSans-Romans-Variable-25x258.ttf", "AnthropicSerif-Romans-Variable-25x258.ttf"] {
            CTFontManagerRegisterFontsForURL(dir.appendingPathComponent(f) as CFURL, .process, nil)
        }
        hasClaudeFonts = NSFont(name: "AnthropicSansVariable-TextRegular", size: 12) != nil
    }

    private static func suffix(_ w: Font.Weight, heavy: String) -> String {
        switch w {
        case .ultraLight, .thin, .light: return "Light"
        case .medium: return "Medium"
        case .semibold: return "Semibold"
        case .bold: return "Bold"
        case .heavy, .black: return heavy
        default: return "Regular"
        }
    }

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if !useSans { return serifFace(size, weight) }
        return sansFace(size, weight)
    }

    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        useSans ? sansFace(size, weight) : serifFace(size, weight)
    }

    private static func sansFace(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        guard hasClaudeFonts else { return .system(size: size, weight: weight) }
        return .custom("AnthropicSansVariable-Text" + suffix(weight, heavy: "Heavy"), fixedSize: size)
    }

    private static func serifFace(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        guard hasClaudeFonts else { return .system(size: size, weight: weight, design: .serif) }
        let cut = size >= 24 ? "Display" : "Text"
        return .custom("AnthropicSerifVariable-\(cut)" + suffix(weight, heavy: "Extrabold"), fixedSize: size)
    }

    static func level(_ p: Double) -> Color { p >= 85 ? red : (p >= 60 ? amber : accent) }
}
