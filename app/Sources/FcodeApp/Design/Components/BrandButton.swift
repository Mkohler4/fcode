import SwiftUI

/// The brand's button system, ported from gunk. Apply with
/// `.buttonStyle(.brandPrimary)`, `.brandSecondary`, `.brandDestructive`, or
/// `.brandIcon`.
struct BrandButtonStyle: ButtonStyle {
  enum Variant {
    case primary
    case secondary
    case destructive
    case icon
  }

  var variant: Variant

  func makeBody(configuration: Configuration) -> some View {
    BrandButtonBody(configuration: configuration, variant: variant)
  }
}

extension ButtonStyle where Self == BrandButtonStyle {
  static var brandPrimary: BrandButtonStyle { .init(variant: .primary) }
  static var brandSecondary: BrandButtonStyle { .init(variant: .secondary) }
  static var brandDestructive: BrandButtonStyle { .init(variant: .destructive) }
  static var brandIcon: BrandButtonStyle { .init(variant: .icon) }
}

private struct BrandButtonBody: View {
  let configuration: ButtonStyle.Configuration
  let variant: BrandButtonStyle.Variant

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false

  var body: some View {
    configuration.label
      .font(BrandTypography.callout)
      .foregroundStyle(foreground)
      .modifier(IconFrame(isIcon: variant == .icon))
      .padding(.horizontal, variant == .icon ? 0 : BrandMetrics.Control.buttonHPadding)
      .padding(.vertical, variant == .icon ? 0 : BrandMetrics.Control.buttonVPadding)
      .background(shape.fill(fill))
      .overlay(shape.strokeBorder(stroke))
      .overlay(
        shape.fill(
          .white.opacity(
            isHovering && isEnabled ? BrandMetrics.Control.hoverHighlightOpacity : 0
          )
        )
      )
      .contentShape(shape)
      .scaleEffect(configuration.isPressed ? BrandMetrics.Control.pressedScale : 1)
      .opacity(isEnabled ? 1 : BrandMetrics.Control.disabledOpacity)
      .animation(BrandMotion.quick, value: isHovering)
      .animation(BrandMotion.quick, value: configuration.isPressed)
      .onHover { isHovering = $0 }
  }

  private var shape: RoundedRectangle {
    RoundedRectangle(
      cornerRadius: BrandMetrics.Control.textButtonRadius,
      style: .continuous
    )
  }

  private var fill: Color {
    switch variant {
    case .primary:
      // A tinted, outlined fill rather than a big solid accent slab — the accent
      // reads as "this is the action" without shouting.
      return BrandColors.accent.opacity(configuration.isPressed ? 0.28 : 0.18)
    case .secondary:
      return isHovering && isEnabled ? BrandColors.surfaceGlass : .clear
    case .destructive:
      return BrandColors.danger.opacity(BrandMetrics.Control.tintedFillOpacity)
    case .icon:
      return isHovering && isEnabled ? BrandColors.surfaceGlass : .clear
    }
  }

  private var stroke: Color {
    switch variant {
    case .primary:
      return BrandColors.accent.opacity(0.55)
    case .secondary:
      return BrandColors.separator
    case .destructive:
      return BrandColors.danger.opacity(BrandMetrics.Control.tintedFillOpacity)
    case .icon:
      return .clear
    }
  }

  private var foreground: Color {
    switch variant {
    case .primary:
      return BrandColors.accent
    case .secondary:
      return BrandColors.textPrimary
    case .destructive:
      return BrandColors.danger
    case .icon:
      return isHovering && isEnabled ? BrandColors.textPrimary : BrandColors.textSecondary
    }
  }
}

private struct IconFrame: ViewModifier {
  let isIcon: Bool

  func body(content: Content) -> some View {
    if isIcon {
      content.frame(
        width: BrandMetrics.Control.iconButtonSize,
        height: BrandMetrics.Control.iconButtonSize
      )
    } else {
      content
    }
  }
}
