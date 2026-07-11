import AppKit
import SwiftUI

/// Named motion tokens ported from gunk. Views must use these — never inline
/// `Animation` values or magic durations.
enum BrandMotion {
  static let quick = Animation.easeOut(duration: 0.15)
  static let standard = Animation.easeInOut(duration: 0.25)
  static let smooth = Animation.easeInOut(duration: 0.4)
  static let settle = Animation.spring(response: 0.45, dampingFraction: 0.62)

  /// Honors the system Reduce Motion setting.
  static var reduceMotion: Bool {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  }
}
