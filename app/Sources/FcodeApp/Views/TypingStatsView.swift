import SwiftUI

/// A compact progress view for the guided-typing mode: your best WPM, average
/// accuracy, totals, and recent sessions — so the practice compounds visibly.
struct TypingStatsView: View {
  @ObservedObject var workspace: WorkspaceModel
  let onClose: () -> Void

  private var store: TypingStatsStore { workspace.typingStatsStore }

  var body: some View {
    let sessions = store.sessions()
    return VStack(alignment: .leading, spacing: BrandMetrics.Spacing.lg) {
      HStack {
        SectionHeader("Typing progress", systemImage: "keyboard")
        Spacer()
        Button {
          onClose()
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.brandIcon)
      }

      if sessions.isEmpty {
        emptyState
      } else {
        summary(sessions)
        recent(sessions)
      }
    }
    .padding(BrandMetrics.Spacing.xl)
    .frame(width: 520, height: 480)
    .background(BrandColors.backgroundPrimary)
  }

  private var emptyState: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
      Text("No sessions yet.")
        .font(BrandTypography.cardTitle)
        .foregroundStyle(BrandColors.textPrimary)
      Text("Trigger inline AI (⌘↩) on a selection, then choose \"Type it yourself\" to practice and start tracking your words per minute.")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func summary(_ sessions: [TypingSession]) -> some View {
    HStack(spacing: BrandMetrics.Spacing.md) {
      metric("BEST WPM", "\(Int(store.bestWPM.rounded()))")
      metric("AVG ACCURACY", "\(Int((store.averageAccuracy * 100).rounded()))%")
      metric("SESSIONS", "\(store.totalSessions)")
      metric("CHARS", "\(store.totalCharacters)")
    }
  }

  private func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label)
        .font(.system(size: 9, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(BrandColors.textTertiary)
      Text(value)
        .font(BrandTypography.cardTitle)
        .monospacedDigit()
        .foregroundStyle(BrandColors.textPrimary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(BrandMetrics.Spacing.md)
    .background(
      RoundedRectangle(cornerRadius: BrandMetrics.Radius.medium, style: .continuous)
        .fill(BrandColors.textPrimary.opacity(0.04))
    )
  }

  private func recent(_ sessions: [TypingSession]) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      Text("RECENT SESSIONS")
        .font(.system(size: 10, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(BrandColors.textTertiary)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(sessions) { session in
            sessionRow(session)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        RoundedRectangle(cornerRadius: BrandMetrics.Radius.medium, style: .continuous)
          .fill(BrandColors.textPrimary.opacity(0.04))
      )
    }
  }

  private func sessionRow(_ session: TypingSession) -> some View {
    HStack(spacing: BrandMetrics.Spacing.md) {
      Text(session.date, format: .dateTime.month().day().hour().minute())
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
      Spacer()
      Text("\(Int(session.wpm.rounded())) WPM")
        .font(BrandTypography.body)
        .monospacedDigit()
        .foregroundStyle(BrandColors.textPrimary)
      Text("\(Int((session.accuracy * 100).rounded()))%")
        .font(BrandTypography.caption)
        .monospacedDigit()
        .foregroundStyle(BrandColors.textSecondary)
        .frame(width: 44, alignment: .trailing)
      Text("\(session.characters) ch")
        .font(BrandTypography.caption)
        .monospacedDigit()
        .foregroundStyle(BrandColors.textTertiary)
        .frame(width: 64, alignment: .trailing)
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.vertical, BrandMetrics.Spacing.sm)
  }
}
