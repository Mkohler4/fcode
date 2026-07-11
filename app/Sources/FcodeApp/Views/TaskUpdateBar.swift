import SwiftUI

/// The prompt-driven "update this task" bar — the reverse flow of fcode. As you
/// work you learn things the plan didn't know; type an instruction here ("split
/// step 3", "the API moved to `client.ts`", "add a follow-up for the reconnect
/// case") and the large model revises the pinned task (or appends a follow-up)
/// for review.
///
/// Context is embedded automatically: the task already names its files, so their
/// contents are sent as grounding — no manual code selection needed. The bar
/// shows which files are included so it's transparent. On top of that, if you've
/// highlighted code in the editor you can *opt in* to attach it with the
/// "Attach selection" button — highlighting is never sent unless you click it.
///
/// It's a slim, non-modal inline bar (not a sheet) so you can fire an update and
/// keep going — the loop only works if updating stays frictionless and next to
/// the work.
struct TaskUpdateBar: View {
  @ObservedObject var workspace: WorkspaceModel
  @State private var instruction = ""
  @State private var attachSelection = false
  @FocusState private var isFieldFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      HStack(spacing: BrandMetrics.Spacing.sm) {
        Image(systemName: "wand.and.stars")
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.accent)

        TextField("Update this task… e.g. “split step 3”, “API moved to client.ts”", text: $instruction)
          .textFieldStyle(.plain)
          .font(BrandTypography.body)
          .foregroundStyle(BrandColors.textPrimary)
          .focused($isFieldFocused)
          .onSubmit(submit)
          .disabled(workspace.isUpdatingTask)

        if workspace.isUpdatingTask {
          ProgressView().controlSize(.small).scaleEffect(0.7)
        } else {
          Button(action: submit) {
            Image(systemName: "return")
          }
          .buttonStyle(.brandIcon)
          .disabled(instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .help("Send the update to the task-update model")
        }
      }
      .padding(.horizontal, BrandMetrics.Spacing.sm)
      .padding(.vertical, BrandMetrics.Spacing.xs)
      .background(
        RoundedRectangle(cornerRadius: BrandMetrics.Radius.small, style: .continuous)
          .fill(BrandColors.backgroundPrimary.opacity(0.5))
          .overlay(
            RoundedRectangle(cornerRadius: BrandMetrics.Radius.small, style: .continuous)
              .strokeBorder(isFieldFocused ? BrandColors.accent.opacity(0.5) : BrandColors.separator)
          )
      )

      HStack(spacing: BrandMetrics.Spacing.sm) {
        contextFiles
        selectionButton
        Spacer(minLength: 0)
        modelHint
      }

      if let summary = workspace.lastTaskUpdateSummary, !workspace.isUpdatingTask {
        HStack(spacing: BrandMetrics.Spacing.xs) {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 10))
            .foregroundStyle(BrandColors.success)
          Text(summary)
            .font(BrandTypography.caption)
            .foregroundStyle(BrandColors.textTertiary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .onAppear { isFieldFocused = true }
  }

  private func submit() {
    let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !workspace.isUpdatingTask else { return }
    // Only attach the highlight if the user opted in *and* a selection still
    // exists; the workspace snapshots it at call time.
    let attach = attachSelection && workspace.editorSelectionSummary != nil
    workspace.requestTaskUpdate(instruction: text, attachSelection: attach)
    // Only clear when the request actually started (guards passed), keeping the
    // bar open and focused so the next update is as cheap as the first.
    if workspace.isUpdatingTask {
      instruction = ""
      isFieldFocused = true
    }
  }

  // MARK: Context

  /// The files this update will embed as grounding — read-only, so you can see
  /// exactly what code the model is being given (the task's own referenced files).
  @ViewBuilder
  private var contextFiles: some View {
    let files = workspace.taskUpdateContextFiles
    if files.isEmpty {
      Label("no files referenced", systemImage: "doc")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
        .help("This task lists no files, so the update is grounded only in the task text. Add a file to a step (e.g. → path/to/file) for richer context.")
    } else {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        Image(systemName: "paperclip")
          .font(.system(size: 10))
          .foregroundStyle(BrandColors.textTertiary)
        ForEach(files, id: \.self) { path in
          Text((path as NSString).lastPathComponent)
            .font(BrandTypography.caption)
            .lineLimit(1)
            .foregroundStyle(BrandColors.textSecondary)
            .padding(.horizontal, BrandMetrics.Spacing.sm)
            .padding(.vertical, 2)
            .background(Capsule().fill(BrandColors.textPrimary.opacity(0.06)))
        }
      }
      .help("These files' contents are sent as context for the update.")
    }
  }

  /// An opt-in button to attach the editor's current highlight as extra context.
  /// Only shown when something is actually selected — click it to toggle the
  /// selection into the next update (it's never sent automatically).
  @ViewBuilder
  private var selectionButton: some View {
    if let summary = workspace.editorSelectionSummary {
      Button {
        attachSelection.toggle()
      } label: {
        HStack(spacing: BrandMetrics.Spacing.xs) {
          Image(systemName: attachSelection ? "checkmark.circle.fill" : "text.viewfinder")
            .font(.system(size: 10))
          Text(attachSelection ? "Selection: \(summary)" : "Attach selection")
            .font(BrandTypography.caption)
            .lineLimit(1)
        }
        .foregroundStyle(attachSelection ? BrandColors.accent : BrandColors.textSecondary)
        .padding(.horizontal, BrandMetrics.Spacing.sm)
        .padding(.vertical, 2)
        .background(
          Capsule().fill(
            attachSelection
              ? BrandColors.accent.opacity(0.15)
              : BrandColors.textPrimary.opacity(0.06)
          )
        )
      }
      .buttonStyle(.plain)
      .help(attachSelection
        ? "Your highlighted code (\(summary)) will be attached to this update. Click to remove."
        : "Attach the code you've highlighted in the editor as extra context for this update.")
    }
  }

  private var modelHint: some View {
    Text("via \(taskUpdateModelName)")
      .font(BrandTypography.caption)
      .foregroundStyle(BrandColors.textTertiary)
      .lineLimit(1)
      .help("Task updates use a separate, larger model (set it in Settings).")
  }

  private var taskUpdateModelName: String {
    LLMSettings.taskUpdateModel(for: LLMSettings.selectedProvider())
  }
}
