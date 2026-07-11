import SwiftUI

/// In-app documentation of the task-list markdown format and the focused
/// workflow, so importing tasks is discoverable rather than guesswork.
struct TaskFormatHelpView: View {
  @ObservedObject var workspace: WorkspaceModel
  let onClose: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.lg) {
      HStack {
        SectionHeader("Task-list format", systemImage: "checklist")
        Spacer()
        Button {
          onClose()
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.brandIcon)
      }

      Text("fcode reads any markdown checklist. Each `- [ ]` is a task. The indented block beneath it becomes a structured, actionable plan.")
        .font(BrandTypography.body)
        .foregroundStyle(BrandColors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)

      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
        label("Sections fcode understands")
        bullet("Goal — one sentence on what to accomplish.")
        bullet("Files — paths become buttons that open in the editor.")
        bullet("Commands — become buttons that run in the terminal.")
        bullet("Steps — `- [ ]` items you tick off as you go.")
        bullet("Done when — `- [ ]` acceptance criteria.")
        bullet("Notes — your per-task scratchpad (kept in the app).")
      }

      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
        label("Example")
        ScrollView {
          Text(Self.example)
            .font(BrandTypography.mono)
            .foregroundStyle(BrandColors.textSecondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(BrandMetrics.Spacing.md)
        }
        .frame(maxHeight: 200)
        .background(
          RoundedRectangle(cornerRadius: BrandMetrics.Radius.medium, style: .continuous)
            .fill(BrandColors.textPrimary.opacity(0.04))
        )
      }

      Text("Terse task? Pin it and press the ✦ button to expand it into this structured form with AI — grounded in your project's files.")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: BrandMetrics.Spacing.md) {
        Button {
          workspace.createStarterTaskList()
          onClose()
        } label: {
          Label("Create starter TASKS.md", systemImage: "plus.square.on.square")
        }
        .buttonStyle(.brandPrimary)
        .disabled(workspace.project == nil)

        Button("Import a checklist…") {
          onClose()
          workspace.importTaskList()
        }
        .buttonStyle(.brandSecondary)
        .disabled(workspace.project == nil)
      }

      Spacer(minLength: 0)
    }
    .padding(BrandMetrics.Spacing.xl)
    .frame(width: 520, height: 620)
    .background(BrandColors.backgroundPrimary)
  }

  private func label(_ text: String) -> some View {
    Text(text.uppercased())
      .font(.system(size: 10, weight: .bold))
      .tracking(0.6)
      .foregroundStyle(BrandColors.textTertiary)
  }

  private func bullet(_ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.sm) {
      Text("•").foregroundStyle(BrandColors.accent)
      Text(text)
        .font(BrandTypography.callout)
        .foregroundStyle(BrandColors.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private static let example = """
  - [ ] Add a /health endpoint
    Goal: expose a liveness check the load balancer can poll.
    Files:
      - src/server/routes.ts — register the route
      - src/server/health.ts — the handler
    Commands:
      - npm test
      - npm run dev
    Steps:
      - [ ] add the health handler returning { ok: true }
      - [ ] register GET /health in routes.ts
      - [ ] add a test for a 200 response
    Done when:
      - [ ] GET /health returns 200 { ok: true }
      - [ ] tests pass
  """
}
