import SwiftUI

/// A preview of a staged inline-AI edit: the original selection vs. the AI's
/// replacement, side by side, so nothing overwrites your code until you accept.
struct InlineEditReviewView: View {
  @ObservedObject var workspace: WorkspaceModel
  let edit: WorkspaceModel.PendingInlineEdit

  var body: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.lg) {
      HStack {
        SectionHeader("Review AI edit", systemImage: "sparkles")
        Spacer()
        Text(edit.fileName)
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textTertiary)
      }

      HStack(alignment: .top, spacing: BrandMetrics.Spacing.md) {
        codeColumn("Selection", edit.original, tint: BrandColors.danger)
        codeColumn("AI replacement", edit.generated, tint: BrandColors.accent)
      }

      HStack(spacing: BrandMetrics.Spacing.md) {
        Spacer()
        Button("Discard") {
          workspace.discardInlineEdit()
        }
        .buttonStyle(.brandSecondary)
        .keyboardShortcut(.cancelAction)

        Button {
          workspace.startTypingEdit()
        } label: {
          Label("Type it yourself", systemImage: "keyboard")
        }
        .buttonStyle(.brandSecondary)
        .help("Learn the code by typing it out — tracks your WPM & accuracy")

        Button("Accept") {
          workspace.acceptInlineEdit()
        }
        .buttonStyle(.brandPrimary)
        .keyboardShortcut(.defaultAction)
      }
    }
    .padding(BrandMetrics.Spacing.xl)
    .frame(width: 720, height: 460)
    .background(BrandColors.backgroundPrimary)
  }

  private func codeColumn(_ title: String, _ code: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        Circle().fill(tint).frame(width: 6, height: 6)
        Text(title.uppercased())
          .font(.system(size: 10, weight: .bold))
          .tracking(0.6)
          .foregroundStyle(BrandColors.textTertiary)
      }
      ScrollView {
        Text(code.isEmpty ? "(empty)" : code)
          .font(BrandTypography.mono)
          .foregroundStyle(BrandColors.textPrimary)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(BrandMetrics.Spacing.md)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        RoundedRectangle(cornerRadius: BrandMetrics.Radius.medium, style: .continuous)
          .fill(BrandColors.textPrimary.opacity(0.04))
      )
    }
  }
}
