import CoreText
import SwiftUI
import UIKit

/// Typography and colour for share stickers (run, intervals, Social Studio).
///
/// Display face: Barlow Condensed (SIL OFL 1.1, Design/Fonts/BarlowCondensed-OFL.txt), the same family of tall,
/// condensed sports numerals Strava, Nike Run Club and Runna use on their share cards. Registered through UIAppFonts
/// (project.yml) and again at runtime if needed; if the font is ever missing, SF Pro Condensed of the same weight is used.
/// Hebrew text has no glyphs in Barlow and falls back to the system Hebrew face automatically.
enum ShareFont {
    enum Weight {
        case semibold, bold, heavy

        var postScriptName: String {
            switch self {
            case .semibold: "BarlowCondensed-SemiBold"
            case .bold: "BarlowCondensed-Bold"
            case .heavy: "BarlowCondensed-ExtraBold"
            }
        }

        var systemWeight: Font.Weight {
            switch self {
            case .semibold: .semibold
            case .bold: .bold
            case .heavy: .heavy
            }
        }
    }

    /// Registers the bundled faces once (a no-op when UIAppFonts already did it) and reports whether they're usable.
    @MainActor private static let available: Bool = {
        if UIFont(name: Weight.bold.postScriptName, size: 12) != nil { return true }
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] where url.lastPathComponent.hasPrefix("BarlowCondensed") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return UIFont(name: Weight.bold.postScriptName, size: 12) != nil
    }()

    /// The display face at a fixed size (stickers are images: they don't follow Dynamic Type).
    @MainActor static func display(_ size: CGFloat, _ weight: Weight = .bold) -> Font {
        available ? .custom(weight.postScriptName, fixedSize: size) : .system(size: size, weight: weight.systemWeight).width(.condensed)
    }
}

enum ShareInk {
    /// FORMA green (Theme.accent's dark variant 0x30d17c), fixed: stickers go on photos, not on the app background.
    static let green = Color(red: 0x30 / 255, green: 0xd1 / 255, blue: 0x7c / 255)
    static let white = Color.white
    static let dim = Color.white.opacity(0.78)
}

extension View {
    /// Two soft shadows (a tight one for edges, a wide one for busy photos): white type stays readable on snow and sky.
    func shareLegible() -> some View {
        shadow(color: .black.opacity(0.45), radius: 1.5, x: 0, y: 1)
            .shadow(color: .black.opacity(0.28), radius: 10, x: 0, y: 2)
    }
}

/// Small-caps style label: condensed semibold, upper-cased (Latin), wide tracking, slightly dimmed.
struct ShareLabel: View {
    let text: String
    var size: CGFloat = 13
    var color: Color = ShareInk.dim

    init(_ text: String, size: CGFloat = 13, color: Color = ShareInk.dim) {
        self.text = text
        self.size = size
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(ShareFont.display(size, .semibold))
            .tracking(size * 0.14)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// A value with its unit on the same baseline ("4:52 /km").
struct ShareValue: View {
    let value: String
    var unit: String?
    var size: CGFloat = 46
    var weight: ShareFont.Weight = .bold
    var color: Color = ShareInk.white

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.08) {
            Text(value)
                .font(ShareFont.display(size, weight))
                .monospacedDigit()
            if let unit, !unit.isEmpty {
                Text(unit)
                    .font(ShareFont.display(size * 0.42, .semibold))
                    .opacity(0.9)
            }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .environment(\.layoutDirection, .leftToRight) // numbers and units read left-to-right in Hebrew too
    }
}

/// The brand mark: a short green bar and the wordmark, tracked out.
struct ShareBrandMark: View {
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: size * 0.5) {
            Capsule().fill(ShareInk.green).frame(width: size * 1.1, height: size * 0.32)
            Text(verbatim: "FORMA")
                .font(ShareFont.display(size * 1.15, .heavy))
                .tracking(size * 0.32)
                .foregroundStyle(ShareInk.white)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
