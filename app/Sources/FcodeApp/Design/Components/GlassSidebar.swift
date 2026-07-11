import SwiftUI

/// The navigation container shell for a sidebar: a glass column with a header
/// slot, a content slot, and an optional footer slot. Ported from gunk.
struct GlassSidebar<Header: View, Content: View, Footer: View>: View {
  @ViewBuilder var header: Header
  @ViewBuilder var content: Content
  @ViewBuilder var footer: Footer

  var body: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.lg) {
      header

      content
        .frame(maxWidth: .infinity, alignment: .leading)

      Spacer(minLength: BrandMetrics.Spacing.sm)

      footer
    }
    .padding(BrandMetrics.Spacing.md)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .brandGlass(cornerRadius: BrandMetrics.Radius.large, elevated: true)
  }
}

extension GlassSidebar where Footer == EmptyView {
  init(
    @ViewBuilder header: () -> Header,
    @ViewBuilder content: () -> Content
  ) {
    self.init(header: header, content: content, footer: { EmptyView() })
  }
}
