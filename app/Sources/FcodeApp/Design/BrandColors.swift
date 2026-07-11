import AppKit
import SwiftUI

/// Semantic color tokens, ported verbatim from gunk's brand palette so fcode
/// renders in the same neutral-graphite glass style. Views must use these
/// tokens — never raw `Color` literals — so the palette can be retuned in one
/// place.
enum BrandColors {
  // MARK: Surfaces

  static let backgroundPrimary = token(
    "BrandBackgroundPrimary",
    light: 0xEFEFF1,
    dark: 0x161618
  )

  static let backgroundSecondary = token(
    "BrandBackgroundSecondary",
    light: 0xF5F5F7,
    dark: 0x1D1D20
  )

  static let backgroundElevated = token(
    "BrandBackgroundElevated",
    light: 0xFFFFFF,
    dark: 0x27272B
  )

  static let backgroundElevatedHover = token(
    "BrandBackgroundElevatedHover",
    light: 0xF4F4F6,
    dark: 0x303036
  )

  static let surfaceGlass = token(
    "BrandSurfaceGlass",
    light: 0xF0F0F2,
    dark: 0x303036
  )

  // MARK: Accent

  static let accent = token(
    "BrandAccent",
    light: 0x4356C7,
    dark: 0x8098FF
  )

  static let accentSecondary = token(
    "BrandAccentSecondary",
    light: 0x36489E,
    dark: 0x6076E8
  )

  // MARK: Text

  static let textPrimary = token(
    "BrandTextPrimary",
    light: 0x1B1B1E,
    dark: 0xF3F3F5
  )

  static let textSecondary = token(
    "BrandTextSecondary",
    light: 0x5E5E66,
    dark: 0x9B9BA2
  )

  static let textTertiary = token(
    "BrandTextTertiary",
    light: 0x8A8A92,
    dark: 0x6C6C74
  )

  // MARK: Status

  static let success = token(
    "BrandSuccess",
    light: 0x4356C7,
    dark: 0x8098FF
  )

  static let warning = token(
    "BrandWarning",
    light: 0xB5832D,
    dark: 0xE7B765
  )

  static let danger = token(
    "BrandDanger",
    light: 0xC04B3E,
    dark: 0xE5786A
  )

  // MARK: Overlays

  static let scrim = token(
    "BrandScrim",
    light: 0x08080A,
    dark: 0x08080A
  )

  // MARK: Lines

  static let separator = token(
    "BrandSeparator",
    light: 0x000000,
    lightAlpha: 0.10,
    dark: 0xFFFFFF,
    darkAlpha: 0.07
  )

  // MARK: Resolution

  /// Builds a dynamic color from the light/dark values. (gunk prefers a named
  /// asset-catalog color; fcode ships no catalog, so it always uses the
  /// dynamic fallback.)
  private static func token(
    _ name: String,
    light: UInt32,
    lightAlpha: CGFloat = 1,
    dark: UInt32,
    darkAlpha: CGFloat = 1
  ) -> Color {
    let dynamic = NSColor(name: NSColor.Name(name)) { appearance in
      let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      return isDark
        ? NSColor(srgbHex: dark, alpha: darkAlpha)
        : NSColor(srgbHex: light, alpha: lightAlpha)
    }
    return Color(nsColor: dynamic)
  }
}

extension Color {
  init(hex: UInt32, opacity: Double = 1) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      opacity: opacity
    )
  }
}

extension NSColor {
  convenience init(srgbHex hex: UInt32, alpha: CGFloat = 1) {
    self.init(
      srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: alpha
    )
  }
}
