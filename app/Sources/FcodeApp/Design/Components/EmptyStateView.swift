import SwiftUI

/// A branded empty-state: an accent glyph above a title, an optional message,
/// and an optional actions row. Adapted from gunk's `EmptyStateView` (which
/// uses the Ooze mascot; fcode uses a plain SF Symbol instead).
struct EmptyStateView<Actions: View>: View {
  let title: String
  var message: String?
  var systemImage: String
  @ViewBuilder var actions: Actions

  init(
    _ title: String,
    message: String? = nil,
    systemImage: String = "scope",
    @ViewBuilder actions: () -> Actions
  ) {
    self.title = title
    self.message = message
    self.systemImage = systemImage
    self.actions = actions()
  }

  var body: some View {
    VStack(spacing: BrandMetrics.Spacing.md) {
      Image(systemName: systemImage)
        .font(.system(size: BrandMetrics.Mark.large, weight: .light))
        .foregroundStyle(BrandColors.accent)

      Text(title)
        .font(BrandTypography.headline)
        .foregroundStyle(BrandColors.textPrimary)

      if let message {
        Text(message)
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textSecondary)
          .multilineTextAlignment(.center)
          .frame(maxWidth: 320)
      }

      actions
        .padding(.top, BrandMetrics.Spacing.xs)
    }
    .padding(BrandMetrics.Spacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

extension EmptyStateView where Actions == EmptyView {
  init(_ title: String, message: String? = nil, systemImage: String = "scope") {
    self.init(title, message: message, systemImage: systemImage) { EmptyView() }
  }
}
