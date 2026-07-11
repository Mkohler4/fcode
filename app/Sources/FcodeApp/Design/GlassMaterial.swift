import SwiftUI

/// The brand's adaptive glass surface, ported from gunk.
///
/// On macOS 26 this applies the real Liquid Glass `glassEffect`; on older
/// systems it falls back to a layered `.ultraThinMaterial` treatment tuned to
/// look intentional, all driven by `BrandMetrics.Glass`.
struct GlassMaterial: ViewModifier {
  var cornerRadius: CGFloat = BrandMetrics.Radius.large
  var elevated: Bool = true

  func body(content: Content) -> some View {
    #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        content
          .glassEffect(
            .regular.tint(BrandColors.surfaceGlass.opacity(BrandMetrics.Glass.tintOpacity)),
            in: .rect(cornerRadius: cornerRadius)
          )
          .overlay(innerTopHighlight)
          .shadow(
            color: .black.opacity(elevated ? BrandMetrics.Glass.shadowOpacity : 0),
            radius: BrandMetrics.Glass.shadowRadius,
            y: BrandMetrics.Glass.shadowYOffset
          )
      } else {
        fallback(content: content)
      }
    #else
      fallback(content: content)
    #endif
  }

  private var innerTopHighlight: some View {
    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      .fill(.clear)
      .overlay(alignment: .top) {
        Rectangle()
          .fill(.white.opacity(BrandMetrics.Glass.innerTopHighlightOpacity))
          .frame(height: 1)
      }
      .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
      .allowsHitTesting(false)
  }

  private func fallback(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    return content
      .background {
        ZStack {
          shape.fill(.ultraThinMaterial)
          shape.fill(BrandColors.surfaceGlass.opacity(BrandMetrics.Glass.tintOpacity))
          shape.fill(
            LinearGradient(
              colors: [
                .white.opacity(BrandMetrics.Glass.sheenOpacity),
                .white.opacity(0),
              ],
              startPoint: .top,
              endPoint: UnitPoint(x: 0.5, y: 0.46)
            )
          )
        }
      }
      .overlay(
        shape.strokeBorder(.white.opacity(BrandMetrics.Glass.strokeOpacity))
      )
      .overlay(innerTopHighlight)
      .clipShape(shape)
      .shadow(
        color: .black.opacity(elevated ? BrandMetrics.Glass.shadowOpacity : 0),
        radius: BrandMetrics.Glass.shadowRadius,
        y: BrandMetrics.Glass.shadowYOffset
      )
  }
}

extension View {
  /// Applies the brand's adaptive glass surface.
  func brandGlass(
    cornerRadius: CGFloat = BrandMetrics.Radius.large,
    elevated: Bool = true
  ) -> some View {
    modifier(GlassMaterial(cornerRadius: cornerRadius, elevated: elevated))
  }

  /// A full-bleed glass header strip — the edge-to-edge counterpart to
  /// `brandGlass`'s floating card.
  func headerGlass() -> some View {
    modifier(HeaderGlassMaterial())
  }
}

private struct HeaderGlassMaterial: ViewModifier {
  func body(content: Content) -> some View {
    #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        content
          .background(.clear)
          .glassEffect(
            .regular.tint(BrandColors.surfaceGlass.opacity(BrandMetrics.Glass.tintOpacity)),
            in: .rect(cornerRadius: 0)
          )
      } else {
        fallback(content: content)
      }
    #else
      fallback(content: content)
    #endif
  }

  private func fallback(content: Content) -> some View {
    content.background {
      ZStack {
        Rectangle().fill(.ultraThinMaterial)
        Rectangle().fill(BrandColors.surfaceGlass.opacity(BrandMetrics.Glass.tintOpacity))
      }
      .ignoresSafeArea()
    }
  }
}
