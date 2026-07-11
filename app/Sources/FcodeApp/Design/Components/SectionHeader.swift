import SwiftUI

/// A branded section heading with an optional accent-tinted glyph. Ported from
/// gunk.
struct SectionHeader: View {
  let title: String
  var systemImage: String?

  init(_ title: String, systemImage: String? = nil) {
    self.title = title
    self.systemImage = systemImage
  }

  var body: some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      if let systemImage {
        Image(systemName: systemImage)
          .font(BrandTypography.headline)
          .foregroundStyle(BrandColors.accent)
      }
      Text(title)
        .font(BrandTypography.headline)
        .foregroundStyle(BrandColors.textPrimary)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}
