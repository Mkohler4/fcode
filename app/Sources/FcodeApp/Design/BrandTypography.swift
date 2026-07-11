import AppKit
import SwiftUI

/// Named type scale ported from gunk. Resolves the brand faces (Space Grotesk /
/// JetBrains Mono) when installed and falls back to the system font otherwise.
enum BrandTypography {
  static let sansFamily = "Space Grotesk"
  static let monoFamily = "JetBrains Mono"

  static let display = sans(size: 34, weight: .semibold)
  static let title = sans(size: 22, weight: .semibold)
  static let headline = sans(size: 15, weight: .semibold)
  static let cardTitle = sans(size: 16, weight: .semibold)
  static let body = sans(size: 13, weight: .regular)
  static let callout = sans(size: 12, weight: .medium)
  static let caption = sans(size: 11, weight: .regular)
  static let mono = monospaced(size: 12, weight: .regular)

  static func sans(size: CGFloat, weight: Font.Weight) -> Font {
    if NSFont(name: sansFamily, size: size) != nil {
      return .custom(sansFamily, size: size).weight(weight)
    }
    return .system(size: size, weight: weight)
  }

  static func monospaced(size: CGFloat, weight: Font.Weight) -> Font {
    if NSFont(name: monoFamily, size: size) != nil {
      return .custom(monoFamily, size: size).weight(weight)
    }
    return .system(size: size, weight: weight, design: .monospaced)
  }
}
