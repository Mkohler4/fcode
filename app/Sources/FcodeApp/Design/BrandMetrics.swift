import SwiftUI

/// Spacing, radius, and glass constants ported from gunk. Views must use these
/// tokens — never magic numbers.
enum BrandMetrics {
  enum Spacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 20
    static let xl: CGFloat = 32
  }

  enum Radius {
    static let small: CGFloat = 6
    static let medium: CGFloat = 11
    static let large: CGFloat = 18
    static let xl: CGFloat = 24
    static let pill: CGFloat = 999
  }

  enum Glass {
    static let tintOpacity: Double = 0.55
    static let strokeOpacity: Double = 0.09
    static let sheenOpacity: Double = 0.16
    static let innerTopHighlightOpacity: Double = 0.10
    static let shadowOpacity: Double = 0.6
    static let shadowRadius: CGFloat = 12
    static let shadowYOffset: CGFloat = 12
  }

  enum Control {
    static let hoverHighlightOpacity: Double = 0.12
    static let pressedScale: CGFloat = 0.98
    static let tintedFillOpacity: Double = 0.14
    static let disabledOpacity: Double = 0.45
    static let iconButtonSize: CGFloat = 26
    // Compact, functional buttons: tight padding + a small (not pill) radius so
    // controls read as tools, not decoration.
    static let buttonHPadding: CGFloat = 9
    static let buttonVPadding: CGFloat = 4
    static let textButtonRadius: CGFloat = 4
  }

  enum Mark {
    static let small: CGFloat = 16
    static let medium: CGFloat = 32
    static let large: CGFloat = 64
    static let hero: CGFloat = 128
  }
}
