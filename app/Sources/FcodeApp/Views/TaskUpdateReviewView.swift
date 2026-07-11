import SwiftUI

/// A preview of a staged task revision: the current task's markdown vs. the
/// model's proposed version (or, for an append, the brand-new task), with the
/// one-line summary of what changed. Nothing is written to the task file until
/// you Accept — the same trust model as `InlineEditReviewView` for code, applied
/// to your own plan.
struct TaskUpdateReviewView: View {
  @ObservedObject var workspace: WorkspaceModel
  let update: WorkspaceModel.PendingTaskUpdate

  private var isAppend: Bool { update.mode == .append }

  var body: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.lg) {
      HStack {
        SectionHeader(
          isAppend ? "Review new task" : "Review task update",
          systemImage: "wand.and.stars"
        )
        Spacer()
        Text(isAppend ? "New task" : "Revise")
          .font(.system(size: 10, weight: .bold))
          .tracking(0.6)
          .foregroundStyle(BrandColors.backgroundPrimary)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(BrandColors.accent))
      }

      if !update.summary.isEmpty {
        HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.xs) {
          Text("SUMMARY")
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(BrandColors.textTertiary)
          Text(update.summary)
            .font(BrandTypography.body)
            .foregroundStyle(BrandColors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      HStack(alignment: .top, spacing: BrandMetrics.Spacing.md) {
        if !isAppend {
          markdownColumn("Current", update.originalMarkdown, tint: BrandColors.danger)
        }
        markdownColumn(
          isAppend ? "New task" : "Proposed",
          update.proposedMarkdown,
          tint: BrandColors.accent
        )
      }

      HStack(spacing: BrandMetrics.Spacing.md) {
        Spacer()
        Button("Discard") {
          workspace.discardTaskUpdate()
        }
        .buttonStyle(.brandSecondary)
        .keyboardShortcut(.cancelAction)

        Button("Accept") {
          workspace.acceptTaskUpdate()
        }
        .buttonStyle(.brandPrimary)
        .keyboardShortcut(.defaultAction)
      }
    }
    .padding(BrandMetrics.Spacing.xl)
    .frame(width: 760, height: 520)
    .background(BrandColors.backgroundPrimary)
  }

  private func markdownColumn(_ title: String, _ markdown: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        Circle().fill(tint).frame(width: 6, height: 6)
        Text(title.uppercased())
          .font(.system(size: 10, weight: .bold))
          .tracking(0.6)
          .foregroundStyle(BrandColors.textTertiary)
      }
      ScrollView {
        Text(markdown.isEmpty ? "(empty)" : markdown)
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
