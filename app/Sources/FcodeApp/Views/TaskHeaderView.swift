import SwiftUI

/// The always-pinned current-task banner at the top of the shell — the whole
/// point of fcode. It doesn't just show a task; it tells you what to DO: the
/// goal in one line, THE next concrete step, the exact files (tap to open) and
/// commands (tap to run), a checkable plan, acceptance criteria, a notes
/// scratchpad, and an "Expand with AI" action that turns a terse task into all
/// of the above.
struct TaskHeaderView: View {
  /// `.banner` is the old full-width strip; `.panel` is the narrow, full-height
  /// column that lives in the bottom dock beside the terminal.
  enum Layout { case banner, panel }

  @ObservedObject var workspace: WorkspaceModel
  var layout: Layout = .banner
  var onClose: (() -> Void)? = nil
  @State private var isExpanded = false

  private var current: FocusTask? { workspace.currentTask }

  var body: some View {
    Group {
      switch layout {
      case .banner: bannerBody
      case .panel: panelBody
      }
    }
    .animation(BrandMotion.standard, value: isExpanded)
    .animation(BrandMotion.standard, value: current)
    .onChange(of: current) { workspace.autoOpenStepFileIfNeeded() }
    .onChange(of: current?.nextStep) { workspace.autoOpenStepFileIfNeeded() }
    .onAppear { workspace.autoOpenStepFileIfNeeded() }
  }

  private var bannerBody: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
      HStack(alignment: .top, spacing: BrandMetrics.Spacing.md) {
        content
        Spacer(minLength: BrandMetrics.Spacing.md)
        trailing
      }

      if let current, isExpanded {
        expandedPlan(current)
      }
    }
    .padding(.horizontal, BrandMetrics.Spacing.lg)
    .padding(.vertical, BrandMetrics.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(BrandColors.backgroundSecondary)
  }

  private var panelBody: some View {
    VStack(spacing: 0) {
      HStack(spacing: BrandMetrics.Spacing.sm) {
        if let onClose {
          Button {
            onClose()
          } label: {
            Image(systemName: "chevron.left")
          }
          .buttonStyle(.brandIcon)
          .help("Close the task panel")
        }
        Spacer(minLength: BrandMetrics.Spacing.sm)
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: BrandMetrics.Spacing.sm) { trailing }
        }
      }
      .padding(.horizontal, BrandMetrics.Spacing.md)
      .padding(.vertical, BrandMetrics.Spacing.sm)

      Rectangle().fill(BrandColors.separator).frame(height: 1)

      ScrollView {
        VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
          content
          if let current, isExpanded {
            expandedPlan(current)
          }
          if let list = workspace.taskList, list.tasks.count > 1 {
            Rectangle()
              .fill(BrandColors.separator)
              .frame(height: 1)
              .padding(.vertical, BrandMetrics.Spacing.sm)
            roadmap(list)
          }
        }
        .padding(.horizontal, BrandMetrics.Spacing.md)
        .padding(.vertical, BrandMetrics.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(BrandColors.backgroundSecondary)
  }

  /// The whole task list as a navigable roadmap — fills the sidebar's height,
  /// shows progress at a glance, and lets you jump to any task. Sections from
  /// the markdown headings group the rows.
  private func roadmap(_ list: TaskList) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      sectionLabel("Roadmap")
      ForEach(Array(list.tasks.enumerated()), id: \.element.id) { index, task in
        let previousSection = index > 0 ? list.tasks[index - 1].section : nil
        if let section = task.section, section != previousSection {
          Text(section)
            .font(BrandTypography.caption.weight(.semibold))
            .foregroundStyle(BrandColors.textTertiary)
            .padding(.top, BrandMetrics.Spacing.xs)
        }
        roadmapRow(task)
      }
    }
  }

  private func roadmapRow(_ task: FocusTask) -> some View {
    let isCurrent = task.lineIndex == current?.lineIndex
    return Button {
      workspace.pinTask(task)
    } label: {
      HStack(spacing: BrandMetrics.Spacing.sm) {
        Image(systemName: task.isDone
          ? "checkmark.circle.fill"
          : (isCurrent ? "scope" : "circle"))
          .font(BrandTypography.caption)
          .foregroundStyle(task.isDone || isCurrent ? BrandColors.accent : BrandColors.textTertiary)
        Text(task.title)
          .font(BrandTypography.callout)
          .lineLimit(1)
          .strikethrough(task.isDone, color: BrandColors.textTertiary)
          .foregroundStyle(isCurrent ? BrandColors.textPrimary : BrandColors.textSecondary)
        Spacer(minLength: BrandMetrics.Spacing.xs)
        if !task.steps.isEmpty {
          Text("\(task.completedStepCount)/\(task.steps.count)")
            .font(BrandTypography.caption)
            .monospacedDigit()
            .foregroundStyle(BrandColors.textTertiary)
        }
      }
      .padding(.vertical, 3)
      .padding(.horizontal, BrandMetrics.Spacing.sm)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: BrandMetrics.Radius.small, style: .continuous)
          .fill(isCurrent ? BrandColors.accent.opacity(0.10) : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(task.isDone ? "Done — jump back to \(task.title)" : "Jump to \(task.title)")
  }

  // MARK: Main content

  @ViewBuilder
  private var content: some View {
    if let list = workspace.taskList {
      if let current {
        VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
          nowLabel(current)
          Text(current.title)
            .font(BrandTypography.cardTitle)
            .foregroundStyle(BrandColors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)

          if let goal = current.summary {
            Text(goal)
              .font(BrandTypography.body)
              .foregroundStyle(BrandColors.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }

          if let why = current.why, !why.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.xs) {
              Text("WHY")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(BrandColors.textTertiary)
              Text(why)
                .font(BrandTypography.body)
                .foregroundStyle(BrandColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }

          if let next = current.nextStep {
            nextStepRow(next)
          }

          if !current.files.isEmpty || !current.commands.isEmpty {
            quickActions(current)
          }

          if !current.hasStructuredPlan {
            expandHint
          }

          if workspace.isTaskUpdateBarPresented {
            TaskUpdateBar(workspace: workspace)
              .padding(.top, BrandMetrics.Spacing.sm)
          }
        }
      } else {
        HStack(spacing: BrandMetrics.Spacing.sm) {
          Image(systemName: "checkmark.seal.fill")
            .foregroundStyle(BrandColors.success)
          Text(list.isEmpty ? "No tasks yet." : "All \(list.tasks.count) tasks done — nice.")
            .font(BrandTypography.cardTitle)
            .foregroundStyle(BrandColors.textPrimary)
        }
      }
    } else {
      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
        Text("No tasks imported")
          .font(BrandTypography.cardTitle)
          .foregroundStyle(BrandColors.textPrimary)
        Text("Import a markdown checklist — or create a starter one — to pin what to do next.")
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textSecondary)
        Button {
          workspace.createStarterTaskList()
        } label: {
          Label("Create starter TASKS.md", systemImage: "plus.square.on.square")
        }
        .buttonStyle(.brandSecondary)
        .disabled(workspace.project == nil)
      }
    }
  }

  private func nowLabel(_ task: FocusTask) -> some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: task.isDone ? "checkmark.seal.fill" : "scope")
        .foregroundStyle(task.isDone ? BrandColors.success : BrandColors.accent)
      Text(task.isDone ? "DONE" : "NOW")
        .font(BrandTypography.caption.weight(.bold))
        .foregroundStyle(task.isDone ? BrandColors.success : BrandColors.accent)
      if workspace.pinnedTaskTitle != nil {
        Image(systemName: "pin.fill")
          .font(.system(size: 8))
          .foregroundStyle(BrandColors.warning)
          .help("Manually pinned — click the list icon to unpin")
      }
      if let section = task.section {
        Text(section)
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textTertiary)
      }
      if !task.steps.isEmpty {
        Text("· \(task.completedStepCount)/\(task.steps.count) steps")
          .font(BrandTypography.caption)
          .monospacedDigit()
          .foregroundStyle(BrandColors.textTertiary)
      }
    }
  }

  /// THE single next action — what to do right now, plus the exact file(s) that
  /// step touches as primary open-buttons (the task navigating you).
  private func nextStepRow(_ step: TaskItem) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
      HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.sm) {
        Text("NEXT")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle(BrandColors.backgroundPrimary)
          .padding(.horizontal, 5)
          .padding(.vertical, 2)
          .background(
            Capsule().fill(BrandColors.accent)
          )
        if let position = stepPosition(step) {
          Text(position)
            .font(BrandTypography.caption)
            .monospacedDigit()
            .foregroundStyle(BrandColors.textTertiary)
        }
        Text(step.text)
          .font(BrandTypography.body)
          .foregroundStyle(BrandColors.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      if !step.commands.isEmpty {
        VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
          ForEach(Array(step.commands.enumerated()), id: \.offset) { _, command in
            commandRow(command)
          }
        }
      }
      if !step.files.isEmpty {
        chipScroller {
          ForEach(step.files) { file in
            fileChip(file, primary: true)
          }
        }
      }
      if step.isCheckable {
        HStack(spacing: BrandMetrics.Spacing.sm) {
          if let previous = previousStep(before: step) {
            Button {
              workspace.setSubtask(previous, done: false)
            } label: {
              Label("Back", systemImage: "arrow.uturn.left")
            }
            .buttonStyle(.brandSecondary)
            .help("Reopen the previous step (\(previous.text)) — e.g. to re-run its command.")
          }
          Button {
            workspace.setSubtask(step, done: true)
          } label: {
            Label(isLastStep(step) ? "Done — finish the steps" : "Done — next step",
                  systemImage: "checkmark.circle.fill")
          }
          .buttonStyle(.brandPrimary)
          .help("Finished this step (ran the command / typed the file)? Check it off and the NEXT step appears.")
        }
      }
    }
    .padding(.top, 2)
  }

  /// The step just before `step` in the task — the one "Back" reopens so you can
  /// revisit or re-run it. It's the last checked-off checkable step preceding it.
  private func previousStep(before step: TaskItem) -> TaskItem? {
    guard let steps = workspace.currentTask?.steps,
          let index = steps.firstIndex(where: { $0.id == step.id }) else { return nil }
    return steps[..<index].last { $0.isCheckable && $0.isDone }
  }

  /// "3 / 9" for the step among its task's steps, so you can see there's more to
  /// go and that checking one off advances you.
  private func stepPosition(_ step: TaskItem) -> String? {
    guard let steps = workspace.currentTask?.steps,
          let index = steps.firstIndex(where: { $0.id == step.id }) else { return nil }
    return "\(index + 1) / \(steps.count)"
  }

  private func isLastStep(_ step: TaskItem) -> Bool {
    guard let steps = workspace.currentTask?.steps else { return false }
    return steps.last(where: { $0.isCheckable })?.id == step.id
  }

  private var expandHint: some View {
    HStack(spacing: BrandMetrics.Spacing.xs) {
      Image(systemName: "sparkles")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.accent)
      Text("Terse task — press Expand with AI for a step-by-step plan.")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
    }
    .padding(.top, 2)
  }

  /// Horizontal chip rows: tap a file to open it, a command to run it. Files the
  /// NEXT step already surfaces are dropped here so they aren't shown twice.
  private func quickActions(_ task: FocusTask) -> some View {
    let stepFiles = Set((task.nextStep?.files ?? []).map(\.path))
    let taskFiles = task.files.filter { !stepFiles.contains($0.path) }
    // Don't re-list commands the steps already carry (that made the row look
    // random and duplicated the NEXT step's command). Show only task-wide ones.
    let stepCommands = Set(task.steps.flatMap(\.commands))
    let taskCommands = task.commands.filter { !stepCommands.contains($0) }
    return VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      if !taskFiles.isEmpty {
        chipScroller {
          ForEach(taskFiles) { file in
            fileChip(file, primary: false)
          }
        }
      }
      if !taskCommands.isEmpty {
        chipScroller {
          ForEach(Array(taskCommands.enumerated()), id: \.offset) { _, command in
            commandChip(command)
          }
        }
      }
    }
    .padding(.top, 2)
  }

  private func chipScroller<Chips: View>(@ViewBuilder _ chips: () -> Chips) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        chips()
      }
    }
  }

  private func fileChip(_ file: TaskFile, primary: Bool) -> some View {
    let exists = workspace.taskFileExists(file.path)
    let isGlob = workspace.isGlobPath(file.path)
    let name = (file.path as NSString).lastPathComponent
    return Button {
      // Never scaffolds: existing files open, new files open as an unsaved draft.
      workspace.openProjectFile(relativePath: file.path)
    } label: {
      Label {
        Text(name.isEmpty ? file.path : name)
          .lineLimit(1)
      } icon: {
        Image(systemName: chipIcon(exists: exists, isGlob: isGlob, path: file.path))
      }
    }
    .buttonStyle(primary && exists
      ? AnyButtonStyle(.brandPrimary)
      : AnyButtonStyle(.brandSecondary))
    .help(chipHelp(file, exists: exists, isGlob: isGlob))
  }

  private func chipIcon(exists: Bool, isGlob: Bool, path: String) -> String {
    if isGlob { return "asterisk" }
    if !exists { return "doc.badge.plus" }
    return FileIcon.symbol(forPath: path)
  }

  private func chipHelp(_ file: TaskFile, exists: Bool, isGlob: Bool) -> String {
    let base = file.note.map { "\(file.path) — \($0)" } ?? file.path
    if isGlob { return "Pick a match for \(base)" }
    if !exists { return "Open \(base) as a new file (saved to disk only when you save it)" }
    return "Open \(base)"
  }

  /// Command chips look deliberately different from file chips: an accent-tinted
  /// "run" pill with a play glyph and monospaced text, so it reads as an action
  /// you execute (not a file you open). The tooltip explains what it does.
  private func commandChip(_ command: String) -> some View {
    Button {
      workspace.runTaskCommand(command)
    } label: {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        Image(systemName: "play.fill")
          .font(.system(size: 8))
        Text(command)
          .font(BrandTypography.mono)
          .lineLimit(1)
      }
      .padding(.horizontal, BrandMetrics.Spacing.sm)
      .padding(.vertical, BrandMetrics.Control.buttonVPadding)
      .background(
        RoundedRectangle(cornerRadius: BrandMetrics.Control.textButtonRadius, style: .continuous)
          .fill(BrandColors.accent.opacity(workspace.terminal.isRunning ? 0.05 : 0.12))
      )
      .overlay(
        RoundedRectangle(cornerRadius: BrandMetrics.Control.textButtonRadius, style: .continuous)
          .strokeBorder(BrandColors.accent.opacity(0.35))
      )
      .foregroundStyle(BrandColors.accent)
      .contentShape(RoundedRectangle(cornerRadius: BrandMetrics.Control.textButtonRadius, style: .continuous))
    }
    .buttonStyle(.plain)
    .disabled(workspace.terminal.isRunning)
    .help(commandHelp(command))
  }

  private func commandHelp(_ command: String) -> String {
    if let explanation = CommandExplainer.explain(command) {
      return "\(explanation) — runs `\(command)` in the terminal"
    }
    return "Run in the project terminal: \(command)"
  }

  // MARK: Trailing controls

  @ViewBuilder
  private var trailing: some View {
    if let list = workspace.taskList {
      HStack(spacing: BrandMetrics.Spacing.sm) {
        Text("\(list.completedCount)/\(list.tasks.count)")
          .font(BrandTypography.callout)
          .monospacedDigit()
          .foregroundStyle(BrandColors.textSecondary)
          .help("Tasks completed out of the total")

        upToDateBadge
        reloadButton
        switchFileMenu

        if current != nil {
          typeOutButton
          updateButton
          expandButton
          // AI expansion is available for every task now — on a terse task it
          // writes the first plan; on a task that already has one it enriches it
          // (more context, sharper steps) and writes it back to TASKS.md.
          aiButton
          doneButton
        }
      }
    } else {
      HStack(spacing: BrandMetrics.Spacing.sm) {
        Button {
          workspace.isTaskFormatHelpPresented = true
        } label: {
          Image(systemName: "questionmark.circle")
        }
        .buttonStyle(.brandIcon)
        .help("What's the task-list format?")

        Button("Import tasks") {
          workspace.importTaskList()
        }
        .buttonStyle(.brandPrimary)
      }
    }
  }

  /// A subtle "synced with disk" pill. fcode auto-reloads the task list when the
  /// file changes underneath it, so this is the steady state — it reassures you
  /// that what you're reading matches `TASKS.md`. The reload button sits beside
  /// it for an explicit re-check.
  private var upToDateBadge: some View {
    HStack(spacing: BrandMetrics.Spacing.xs) {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 9))
        .foregroundStyle(BrandColors.success)
      Text("Up to date")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
    }
    .padding(.horizontal, BrandMetrics.Spacing.sm)
    .padding(.vertical, 2)
    .background(Capsule().fill(BrandColors.success.opacity(0.12)))
    .help(syncedHelp)
  }

  private var syncedHelp: String {
    guard let at = workspace.taskListSyncedAt else {
      return "The task list reflects the file on disk. fcode reloads it automatically when the file changes."
    }
    return "In sync with disk (last checked \(Self.timeFormatter.string(from: at))). fcode reloads automatically when the file changes — or click reload to check now."
  }

  private var reloadButton: some View {
    Button {
      workspace.reloadTaskList()
    } label: {
      Image(systemName: "arrow.clockwise")
    }
    .buttonStyle(.brandIcon)
    .help("Re-check the task file on disk and reload it if it changed")
  }

  /// Switches which markdown file drives fcode. Lists the project's task-like
  /// `.md` files for one-click switching (so you can hop between phase task
  /// lists), with a checkmark on the one that's loaded, plus a "Choose…" escape
  /// hatch that opens the file panel. This is the quick task-file switcher.
  private var switchFileMenu: some View {
    Menu {
      if taskFileCandidates.isEmpty {
        Text("No .md files found in this project")
      } else {
        ForEach(taskFileCandidates, id: \.url) { file in
          Button {
            workspace.loadTaskList(from: file.url)
          } label: {
            if isCurrentTaskFile(file) {
              Label(file.relativePath, systemImage: "checkmark")
            } else {
              Text(file.relativePath)
            }
          }
        }
      }
      Divider()
      Button("Choose task file…") {
        workspace.importTaskList()
      }
    } label: {
      Image(systemName: "arrow.left.arrow.right")
    }
    .menuIndicator(.hidden)
    .frame(width: BrandMetrics.Control.iconButtonSize, height: BrandMetrics.Control.iconButtonSize)
    .help("Switch the task file driving fcode")
  }

  /// The project's markdown files, ranked so task-ish ones (in a `tasks/` dir or
  /// with "task" in the name) come first, capped so the menu stays short.
  private var taskFileCandidates: [QuickOpenFile] {
    workspace.fileIndex
      .filter { $0.relativePath.lowercased().hasSuffix(".md") }
      .sorted { lhs, rhs in
        let lScore = taskiness(lhs.relativePath)
        let rScore = taskiness(rhs.relativePath)
        if lScore != rScore { return lScore > rScore }
        return lhs.relativePath < rhs.relativePath
      }
      .prefix(15)
      .map { $0 }
  }

  private func taskiness(_ path: String) -> Int {
    let lower = path.lowercased()
    var score = 0
    if lower.contains("/tasks/") || lower.hasPrefix("tasks/") { score += 2 }
    if lower.contains("task") { score += 1 }
    if lower.hasSuffix("tasks.md") { score += 1 }
    return score
  }

  private func isCurrentTaskFile(_ file: QuickOpenFile) -> Bool {
    workspace.taskList?.sourceURL.standardizedFileURL == file.url.standardizedFileURL
  }

  private static let timeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "h:mm:ss a"
    return formatter
  }()

  @ViewBuilder
  private var typeOutButton: some View {
    if workspace.isSolvingTask {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        ProgressView().controlSize(.small).scaleEffect(0.7)
      }
      .frame(width: BrandMetrics.Control.iconButtonSize)
    } else {
      Button {
        workspace.startTypingTask()
      } label: {
        Image(systemName: "keyboard")
      }
      .buttonStyle(.brandIcon)
      .disabled(workspace.typingExercise != nil)
      .help("Type out this task: the AI writes the change, you type it in yourself")
    }
  }

  private var expandButton: some View {
    Button {
      isExpanded.toggle()
    } label: {
      Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
    }
    .buttonStyle(.brandIcon)
    .help(isExpanded ? "Hide the full plan" : "Show the full plan & notes")
  }

  /// Toggles the prompt-driven task-update bar — describe a change (optionally
  /// with selected code) and a large model revises this task or appends a
  /// follow-up. Lives beside Expand / Type-out so the task-level AI actions
  /// share a home.
  private var updateButton: some View {
    Button {
      workspace.isTaskUpdateBarPresented.toggle()
    } label: {
      Image(systemName: "wand.and.stars")
    }
    .buttonStyle(.brandIcon)
    .help("Update this task with AI — type an instruction (and optionally select code as context); a larger model revises the task for review")
  }

  @ViewBuilder
  private var aiButton: some View {
    if workspace.isExpandingTask {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        ProgressView().controlSize(.small).scaleEffect(0.7)
      }
      .frame(width: BrandMetrics.Control.iconButtonSize)
    } else {
      Button {
        isExpanded = true
        workspace.expandCurrentTask()
      } label: {
        Image(systemName: "sparkles")
      }
      .buttonStyle(.brandIcon)
      .help(current?.hasStructuredPlan == true
        ? "Enrich this task with AI — more context & sharper steps, written back to TASKS.md (your checked-off steps are kept)"
        : "Expand this task into a step-by-step plan with AI (written back to TASKS.md)")
    }
  }

  @ViewBuilder
  private var doneButton: some View {
    if current?.isDone == true {
      Button("Reopen") {
        workspace.reopenCurrentTask()
      }
      .buttonStyle(.brandSecondary)
      .help("Mark this task not done again")
    } else {
      let ready = current?.acceptanceSatisfied ?? true
      Button("Done") {
        workspace.completeCurrentTask()
        isExpanded = false
      }
      .buttonStyle(ready ? AnyButtonStyle(.brandPrimary) : AnyButtonStyle(.brandSecondary))
      .keyboardShortcut(.return, modifiers: [.command, .shift])
      .help(ready
        ? "Mark the current task done (rewrites the source markdown)"
        : "Tip: tick the Done-when criteria first")
    }
  }

  // MARK: Expanded full plan

  private func expandedPlan(_ task: FocusTask) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.md) {
        // Why first: the rationale you read before the steps.
        if let why = task.why { planText("Why", why) }
        if let goal = task.goal {
          planText("Goal", goal)
        }
        if let prereq = task.prerequisites { planText("Prerequisites", prereq) }
        if !task.steps.isEmpty {
          stepsSection(task.steps)
        }
        if !task.doneWhen.isEmpty {
          checkSection("Done when", items: task.doneWhen)
        }
        if let tests = task.tests { planText("Tests", tests) }

        if !task.hasStructuredPlan, let details = task.details {
          planText("Detail", details, mono: true)
        }

        notesEditor(task)
      }
      .padding(BrandMetrics.Spacing.md)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(maxHeight: 360)
    .background(
      RoundedRectangle(cornerRadius: BrandMetrics.Radius.medium, style: .continuous)
        .fill(BrandColors.textPrimary.opacity(0.04))
    )
  }

  /// The Steps list, rendered so you can actually READ the task: numbered in
  /// order, each with its own file(s) to open and command(s) to run inline —
  /// not scattered into one flat chip row divorced from the steps.
  private func stepsSection(_ steps: [TaskItem]) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
      sectionLabel("Steps")
      ForEach(Array(steps.enumerated()), id: \.element.id) { index, item in
        stepRow(item, number: index + 1)
      }
    }
  }

  private func stepRow(_ item: TaskItem, number: Int) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      Button {
        guard item.isCheckable else { return }
        workspace.setSubtask(item, done: !item.isDone)
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.sm) {
          Image(systemName: item.isDone
            ? "checkmark.circle.fill"
            : (item.isCheckable ? "circle" : "minus"))
            .foregroundStyle(item.isDone ? BrandColors.accent : BrandColors.textTertiary)
          Text("\(number).")
            .font(BrandTypography.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(BrandColors.textTertiary)
          Text(item.text)
            .font(BrandTypography.body)
            .strikethrough(item.isDone, color: BrandColors.textTertiary)
            .foregroundStyle(item.isDone ? BrandColors.textTertiary : BrandColors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!item.isCheckable)

      if !item.files.isEmpty {
        chipScroller {
          ForEach(item.files) { file in
            fileChip(file, primary: false)
          }
        }
        .padding(.leading, 26)
      }

      if !item.commands.isEmpty {
        VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
          ForEach(Array(item.commands.enumerated()), id: \.offset) { _, command in
            commandRow(command)
          }
        }
        .padding(.leading, 26)
      }
    }
  }

  /// A command in the reader: the runnable pill plus a muted line explaining
  /// what it does, so you know why you're running it before you hit it.
  private func commandRow(_ command: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.sm) {
      commandChip(command)
      if let explanation = CommandExplainer.explain(command) {
        Text(explanation)
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textTertiary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
  }

  private func planText(_ label: String, _ value: String, mono: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      sectionLabel(label)
      Text(value)
        .font(mono ? BrandTypography.mono : BrandTypography.body)
        .foregroundStyle(BrandColors.textSecondary)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func checkSection(_ label: String, items: [TaskItem]) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      sectionLabel(label)
      ForEach(items) { item in
        checkRow(item)
      }
    }
  }

  private func checkRow(_ item: TaskItem) -> some View {
    Button {
      guard item.isCheckable else { return }
      workspace.setSubtask(item, done: !item.isDone)
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: BrandMetrics.Spacing.sm) {
        Image(systemName: item.isDone
          ? "checkmark.circle.fill"
          : (item.isCheckable ? "circle" : "minus"))
          .foregroundStyle(item.isDone ? BrandColors.accent : BrandColors.textTertiary)
        Text(item.text)
          .font(BrandTypography.body)
          .strikethrough(item.isDone, color: BrandColors.textTertiary)
          .foregroundStyle(item.isDone ? BrandColors.textTertiary : BrandColors.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!item.isCheckable)
  }

  private func notesEditor(_ task: FocusTask) -> some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.xs) {
      sectionLabel("Notes")
      TaskNotesEditor(workspace: workspace, task: task)
    }
  }

  private func sectionLabel(_ text: String) -> some View {
    Text(text.uppercased())
      .font(.system(size: 10, weight: .bold))
      .tracking(0.6)
      .foregroundStyle(BrandColors.textTertiary)
  }
}

/// A per-task scratchpad that persists (keyed to the task) across relaunches.
private struct TaskNotesEditor: View {
  @ObservedObject var workspace: WorkspaceModel
  let task: FocusTask
  @State private var text = ""

  var body: some View {
    TextEditor(text: $text)
      .font(BrandTypography.body)
      .foregroundStyle(BrandColors.textPrimary)
      .scrollContentBackground(.hidden)
      .frame(minHeight: 64, maxHeight: 120)
      .padding(BrandMetrics.Spacing.sm)
      .background(
        RoundedRectangle(cornerRadius: BrandMetrics.Radius.small, style: .continuous)
          .fill(BrandColors.backgroundPrimary.opacity(0.5))
          .overlay(
            RoundedRectangle(cornerRadius: BrandMetrics.Radius.small, style: .continuous)
              .strokeBorder(BrandColors.separator)
          )
      )
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text("What did you do, what's left…")
            .font(BrandTypography.body)
            .foregroundStyle(BrandColors.textTertiary)
            .padding(BrandMetrics.Spacing.sm)
            .padding(.leading, 4)
            .allowsHitTesting(false)
        }
      }
      .task(id: task.title) {
        text = workspace.taskNotes(for: task)
      }
      .onChange(of: text) {
        workspace.setTaskNotes(text, for: task)
      }
  }
}

/// Lets us choose a brand button style at runtime (primary vs secondary).
struct AnyButtonStyle: ButtonStyle {
  private let makeBody: (Configuration) -> AnyView

  init<S: ButtonStyle>(_ style: S) {
    makeBody = { configuration in
      AnyView(style.makeBody(configuration: configuration))
    }
  }

  func makeBody(configuration: Configuration) -> some View {
    makeBody(configuration)
  }
}
