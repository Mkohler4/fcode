import SwiftUI

/// A slim, non-modal heads-up bar shown over the editor during a "type it
/// yourself" session. It never takes keyboard focus — you type straight into
/// the file, tracing the greyed-out target — while this shows live WPM /
/// accuracy / progress and lets you finish or cancel.
struct TypingHUDView: View {
  @ObservedObject var workspace: WorkspaceModel
  let exercise: WorkspaceModel.TypingExercise

  var body: some View {
    let progress = workspace.typingProgress
    let isFree = progress?.isFreeMode == true
    HStack(spacing: BrandMetrics.Spacing.md) {
      Image(systemName: isFree ? "pencil.line" : "keyboard")
        .foregroundStyle(BrandColors.accent)
      Text("Type it yourself")
        .font(BrandTypography.callout.weight(.semibold))
        .foregroundStyle(BrandColors.textPrimary)
      Text(exercise.fileName)
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
        .lineLimit(1)

      modePill(isFree: isFree)

      Divider().frame(height: 16)

      stat("WPM", "\(Int((progress?.wpm ?? 0).rounded()))")
      stat("ACC", "\(Int(((progress?.accuracy ?? 1) * 100).rounded()))%")
      stat("DONE", "\(Int(((progress?.progress ?? 0) * 100).rounded()))%")
      if let own = progress?.ownCharacters, own > 0 {
        stat("YOURS", "\(own)")
      }

      Spacer(minLength: BrandMetrics.Spacing.sm)

      Text(isFree ? "Writing your own · esc to resume" : "Type the greyed text · ⌘I to add your own")
        .font(BrandTypography.caption)
        .foregroundStyle(isFree ? BrandColors.accent : BrandColors.textTertiary)

      Button("Cancel") {
        workspace.cancelTypingEdit()
      }
      .buttonStyle(.brandSecondary)

      Button(progress?.reachedEnd == true ? "Done" : "Finish") {
        workspace.finishTypingSession()
      }
      .buttonStyle(.brandPrimary)
      .help("Stop and record this session")
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.vertical, BrandMetrics.Spacing.sm)
    .frame(maxWidth: .infinity)
    .brandGlass(cornerRadius: BrandMetrics.Radius.medium)
    .padding(BrandMetrics.Spacing.sm)
  }

  /// A small pill that names the active mode (and how to switch).
  private func modePill(isFree: Bool) -> some View {
    Text(isFree ? "YOUR EDIT" : "TRACING")
      .font(.system(size: 9, weight: .bold))
      .tracking(0.6)
      .foregroundStyle(isFree ? BrandColors.accent : BrandColors.textSecondary)
      .padding(.horizontal, BrandMetrics.Spacing.sm)
      .padding(.vertical, 2)
      .background(
        Capsule().fill((isFree ? BrandColors.accent : BrandColors.textSecondary).opacity(0.14))
      )
  }

  private func stat(_ label: String, _ value: String) -> some View {
    HStack(spacing: BrandMetrics.Spacing.xs) {
      Text(label)
        .font(.system(size: 9, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(BrandColors.textTertiary)
      Text(value)
        .font(BrandTypography.callout)
        .monospacedDigit()
        .foregroundStyle(BrandColors.textPrimary)
    }
  }
}
