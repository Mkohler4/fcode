import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// The single source of truth for a focused session: the open project, the
/// imported task list, the one open file, the terminal, and the inline AI.
@MainActor
final class WorkspaceModel: ObservableObject {
  // MARK: Project
  @Published private(set) var project: ProjectInfo?

  // MARK: Tasks
  @Published private(set) var taskList: TaskList?
  /// Raw markdown of the task source, kept so check-off rewrites are lossless.
  private var taskMarkdown: String = ""
  /// The task the user has manually pinned as "current", by title. `nil` means
  /// "the first unfinished task". Kept by title so it survives rewrites that
  /// shift line numbers.
  @Published private(set) var pinnedTaskTitle: String?
  /// True while the AI is expanding the current task into a structured plan.
  @Published private(set) var isExpandingTask = false
  /// True while the large model is revising the current task (the "living task
  /// list" loop). Separate from `isExpandingTask` so its guards don't collide.
  @Published private(set) var isUpdatingTask = false
  /// A staged task revision awaiting the user's Accept / Discard.
  @Published var pendingTaskUpdate: PendingTaskUpdate?
  /// Whether the prompt-driven task-update bar is showing. Lives here (not as
  /// view-local state) so the ⌥⌘U command can open it and the header observes it.
  @Published var isTaskUpdateBarPresented = false
  /// The summary of the most recently applied task update, shown as a subtle
  /// inline confirmation in the bar so the loop can keep flowing.
  @Published private(set) var lastTaskUpdateSummary: String?
  /// Whether the task-format help sheet is showing.
  @Published var isTaskFormatHelpPresented = false
  /// When the loaded task list was last read from / confirmed against disk —
  /// set on load, on every external reload, and on a manual reload check. Drives
  /// the "up to date" badge next to the reload button in the task header.
  @Published private(set) var taskListSyncedAt: Date?

  // MARK: Editor
  @Published private(set) var openFileURL: URL?
  @Published var editorText: String = ""
  private var savedText: String = ""
  /// True when the open file is a new draft that doesn't exist on disk yet —
  /// clicking a "new" task file opens it here instead of scaffolding an empty
  /// file; it's written only when you save (⌘S) or type it out.
  @Published private(set) var isDraftFile = false

  var isDirty: Bool {
    openFileURL != nil && (isDraftFile || editorText != savedText)
  }

  let editorBridge = EditorBridge()

  // MARK: Quick Open
  @Published var isQuickOpenPresented = false {
    didSet {
      if !isQuickOpenPresented { pendingFileMatches = [] }
    }
  }
  @Published private(set) var fileIndex: [QuickOpenFile] = []
  /// Most-recently-opened files (most recent first), for quick re-navigation.
  @Published private(set) var recentFiles: [QuickOpenFile] = []
  /// When a task ref resolves to several files (a glob / ambiguous path), the
  /// picker opens scoped to these matches so you pick one instead of failing.
  @Published var pendingFileMatches: [QuickOpenFile] = []

  /// When on, becoming the current task (or advancing to the next step)
  /// auto-opens that step's primary file. Opt-in, persisted, off by default.
  @Published var autoOpenStepFile: Bool {
    didSet {
      userDefaults.set(autoOpenStepFile, forKey: autoOpenStepFileKey)
      if autoOpenStepFile {
        lastAutoOpenedPath = nil
        autoOpenStepFileIfNeeded()
      }
    }
  }
  /// The last path auto-opened, so we don't re-open it on every re-render.
  private var lastAutoOpenedPath: String?

  // MARK: Terminal
  @Published var isTerminalExpanded = false
  let terminal = TerminalRunner()

  /// Watches the project tree so the file browser + index update in real time,
  /// and so an external edit to the loaded task list reloads it live.
  private lazy var fileWatcher = FileWatcher { [weak self] in
    Task { @MainActor in
      self?.reindexFiles()
      self?.reloadTaskListIfChangedExternally()
    }
  }

  /// The task now lives in the bottom dock beside the terminal instead of a
  /// banner above the editor, so it can be opened/closed to give the code the
  /// whole screen. Open by default.
  @Published var isTaskPanelOpen = true

  // MARK: Settings / AI
  @Published var isSettingsPresented = false
  @Published private(set) var aiState: AIState = .idle
  @Published var banner: Banner?

  enum AIState: Equatable {
    case idle
    case generating
  }

  struct Banner: Equatable {
    enum Kind { case info, error, success }
    let kind: Kind
    let message: String
  }

  let secretStore: SecretStore
  private let projectStore: ProjectStore
  private let userDefaults: UserDefaults
  private lazy var inlineAI = InlineAIService(secretStore: secretStore, userDefaults: userDefaults)
  private lazy var taskExpander = TaskExpansionService(secretStore: secretStore, userDefaults: userDefaults)
  private lazy var taskSolver = TaskSolveService(secretStore: secretStore, userDefaults: userDefaults)
  private lazy var taskUpdater = TaskUpdateService(secretStore: secretStore, userDefaults: userDefaults)

  private let lastTaskFileKey = "fcode.tasks.lastFile"
  private let lastOpenFileKey = "fcode.editor.lastFile"
  private let taskNotesKey = "fcode.tasks.notes"
  private let autoOpenStepFileKey = "fcode.tasks.autoOpenStepFile"

  init(
    secretStore: SecretStore = FileSecretStore(),
    projectStore: ProjectStore = ProjectStore(),
    userDefaults: UserDefaults = .standard
  ) {
    self.secretStore = secretStore
    self.projectStore = projectStore
    self.userDefaults = userDefaults
    self.autoOpenStepFile = userDefaults.bool(forKey: autoOpenStepFileKey)
    terminal.onFinish = { [weak self] in self?.reindexFiles() }
  }

  // MARK: Lifecycle

  func onLaunch() {
    if let restored = projectStore.restore() {
      apply(project: restored)
    }
  }

  var hasAnyKeyConfigured: Bool {
    LLMSettings.hasKey(
      for: LLMSettings.selectedProvider(userDefaults: userDefaults),
      secretStore: secretStore
    )
  }

  /// The AI provider currently active app-wide (drives inline AI, expansion,
  /// solving, and task updates). Shown as a badge in the top bar.
  var selectedProvider: LLMProvider {
    LLMSettings.selectedProvider(userDefaults: userDefaults)
  }

  /// Switches the active provider and republishes so views (e.g. the top-bar
  /// badge) update live rather than only after the Settings sheet is dismissed.
  func setSelectedProvider(_ provider: LLMProvider) {
    LLMSettings.setSelectedProvider(provider, userDefaults: userDefaults)
    objectWillChange.send()
  }

  // MARK: Project

  func chooseProject() {
    let suggestion = project?.url ?? ProjectStore.defaultProjectURL
    if let chosen = projectStore.chooseFolder(startingAt: suggestion) {
      apply(project: chosen)
    }
  }

  /// Imports the default `gunk` project without a panel, when available.
  func importDefaultProject() {
    guard let url = ProjectStore.defaultProjectURL else {
      chooseProject()
      return
    }
    let info = ProjectInfo(url: url)
    projectStore.save(url: url)
    apply(project: info)
  }

  private func apply(project: ProjectInfo) {
    self.project = project
    terminal.workingDirectory = project.url
    fileWatcher.start(path: project.url.path)
    reindexFiles()
    restoreLastTaskFile()
    restoreLastOpenFile()
  }

  private func reindexFiles() {
    guard let project else {
      fileIndex = []
      return
    }
    let root = project.url
    Task.detached(priority: .userInitiated) {
      let files = QuickOpen.index(root: root)
      await MainActor.run {
        self.fileIndex = files
      }
    }
  }

  // MARK: Tasks

  func importTaskList() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "md")].compactMap { $0 }
    panel.allowsOtherFileTypes = true
    panel.prompt = "Import tasks"
    panel.message = "Choose a markdown file with a checklist of tasks."
    if let project {
      let tasksDir = project.url.appendingPathComponent("docs/tasks", isDirectory: true)
      panel.directoryURL = FileManager.default.fileExists(atPath: tasksDir.path)
        ? tasksDir
        : project.url
    }

    guard panel.runModal() == .OK, let url = panel.url else {
      return
    }
    loadTaskList(from: url)
  }

  func loadTaskList(from url: URL) {
    guard let markdown = try? String(contentsOf: url, encoding: .utf8) else {
      banner = Banner(kind: .error, message: "Couldn't read task file.")
      return
    }
    taskMarkdown = markdown
    pinnedTaskTitle = nil
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    taskList = list
    taskListSyncedAt = Date()
    if let project {
      userDefaults.set(url.path, forKey: taskFileKey(for: project))
    }
    if list.isEmpty {
      banner = Banner(kind: .info, message: "No `- [ ]` checklist items found in that file.")
    }
  }

  /// Re-reads the loaded task list from disk when the file changed underneath
  /// us — edited in another editor, regenerated by a script, git checkout, file
  /// sync, etc. Fired by the project's FSEvents watcher (debounced).
  ///
  /// Guards keep it safe:
  /// - skips when the on-disk content already matches `taskMarkdown`, which is
  ///   the case right after our own check-off / accept writes, so there's no
  ///   reload loop;
  /// - skips while an AI expansion/update is in flight, so we don't clobber an
  ///   operation that is about to write the file itself;
  /// - preserves the manual pin (by title) when that task still exists, and
  ///   leaves the list untouched if the file was transiently removed/renamed.
  private func reloadTaskListIfChangedExternally() {
    guard let url = taskList?.sourceURL else { return }
    guard !isExpandingTask, !isUpdatingTask else { return }
    guard let markdown = try? String(contentsOf: url, encoding: .utf8) else { return }
    guard markdown != taskMarkdown else { return }
    applyReloadedTaskMarkdown(markdown, from: url)
    banner = Banner(kind: .info, message: "Task list reloaded — it changed on disk.")
  }

  /// Manually re-check the loaded task file and reload it if it changed on disk.
  /// Wired to the reload button in the task header. Unlike the watcher path this
  /// always gives feedback — reloaded, already current, or unreadable — and it
  /// refreshes `taskListSyncedAt` either way so the "up to date" badge is fresh.
  func reloadTaskList() {
    guard let url = taskList?.sourceURL else {
      banner = Banner(kind: .info, message: "No task list loaded to reload.")
      return
    }
    guard let markdown = try? String(contentsOf: url, encoding: .utf8) else {
      banner = Banner(kind: .error, message: "Couldn't read the task file.")
      return
    }
    if markdown == taskMarkdown {
      taskListSyncedAt = Date()
      banner = Banner(kind: .success, message: "Task list is up to date.")
      return
    }
    applyReloadedTaskMarkdown(markdown, from: url)
    banner = Banner(kind: .success, message: "Task list reloaded from disk.")
  }

  /// Swaps in freshly-read task markdown, reparses, and keeps the manual pin when
  /// that task still exists. Shared by the live watcher and the manual reload.
  private func applyReloadedTaskMarkdown(_ markdown: String, from url: URL) {
    taskMarkdown = markdown
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    taskList = list
    if let pinned = pinnedTaskTitle,
       !list.tasks.contains(where: { $0.title == pinned }) {
      pinnedTaskTitle = nil
    }
    taskListSyncedAt = Date()
  }

  /// UserDefaults key for the task file last loaded in a *specific* project, so
  /// opening a different repo doesn't drag the previous repo's task list along.
  private func taskFileKey(for project: ProjectInfo) -> String {
    "\(lastTaskFileKey).\(project.url.standardizedFileURL.path)"
  }

  /// Per-project key for the last file open in the editor (same reasoning).
  private func openFileKey(for project: ProjectInfo) -> String {
    "\(lastOpenFileKey).\(project.url.standardizedFileURL.path)"
  }

  /// Drops any loaded task list — used when a newly opened project has none.
  private func clearTaskList() {
    taskMarkdown = ""
    pinnedTaskTitle = nil
    taskList = nil
  }

  /// Closes whatever file is in the editor — used when switching to a project
  /// that has no remembered/open file of its own.
  private func clearEditor() {
    openFileURL = nil
    editorText = ""
    savedText = ""
    isDraftFile = false
  }

  /// The task pinned at the top: the user's manual pick (by title), else the
  /// first unfinished task.
  var currentTask: FocusTask? {
    guard let list = taskList else { return nil }
    if let pinnedTaskTitle,
       let pinned = list.tasks.first(where: { $0.title == pinnedTaskTitle }) {
      return pinned
    }
    return list.firstUnfinished
  }

  /// Manually pin a task as current (overrides "first unfinished").
  func pinTask(_ task: FocusTask) {
    pinnedTaskTitle = task.title
  }

  /// Clear a manual pin, returning to "first unfinished".
  func clearPinnedTask() {
    pinnedTaskTitle = nil
  }

  /// Skip the current task: pin the next unfinished task after it.
  func skipCurrentTask() {
    guard let list = taskList, let current = currentTask,
          let idx = list.tasks.firstIndex(where: { $0.lineIndex == current.lineIndex }) else {
      return
    }
    if let next = list.tasks[(idx + 1)...].first(where: { !$0.isDone }) {
      pinnedTaskTitle = next.title
    } else if let wrap = list.tasks.first(where: { !$0.isDone && $0.lineIndex != current.lineIndex }) {
      pinnedTaskTitle = wrap.title
    }
  }

  private func restoreLastTaskFile() {
    guard let project else { return }
    // 1) The task file remembered for THIS project.
    if let path = userDefaults.string(forKey: taskFileKey(for: project)),
       FileManager.default.fileExists(atPath: path) {
      loadTaskList(from: URL(fileURLWithPath: path))
      return
    }
    // 2) Fall back to the project's own TASKS.md if it has one.
    let tasksURL = project.url.appendingPathComponent("TASKS.md")
    if FileManager.default.fileExists(atPath: tasksURL.path) {
      loadTaskList(from: tasksURL)
      return
    }
    // 3) Nothing for this project — clear any list left over from another one.
    clearTaskList()
  }

  /// Marks the current task done, rewriting the source file, then clears the
  /// pin so focus advances to the next unfinished task.
  func completeCurrentTask() {
    guard let current = currentTask else {
      return
    }
    setTask(current, done: true)
    pinnedTaskTitle = nil
  }

  /// Re-opens the current task (marks it not-done), keeping it pinned so focus
  /// stays on it — lets you go back and forth.
  func reopenCurrentTask() {
    guard let current = currentTask, current.isDone else { return }
    pinnedTaskTitle = current.title
    setTask(current, done: false)
  }

  /// Toggles any task's done state (used by the task picker, both directions).
  func toggleTask(_ task: FocusTask) {
    setTask(task, done: !task.isDone)
  }

  func setTask(_ task: FocusTask, done: Bool) {
    rewriteTaskMarkdown { markdown in
      TaskMarkdownParser.setDone(done, lineIndex: task.lineIndex, in: markdown)
    }
  }

  /// Toggles a checkable step / acceptance item, rewriting exactly its line.
  func setSubtask(_ item: TaskItem, done: Bool) {
    guard item.isCheckable else { return }
    rewriteTaskMarkdown { markdown in
      TaskMarkdownParser.setDone(done, lineIndex: item.lineIndex, in: markdown)
    }
  }

  /// Applies a pure rewrite of the task markdown, persists it, and reparses.
  private func rewriteTaskMarkdown(_ transform: (String) -> String) {
    guard let list = taskList else { return }
    let updated = transform(taskMarkdown)
    guard updated != taskMarkdown else { return }
    do {
      try updated.write(to: list.sourceURL, atomically: true, encoding: .utf8)
      taskMarkdown = updated
      taskList = TaskMarkdownParser.parse(updated, sourceURL: list.sourceURL)
    } catch {
      banner = Banner(kind: .error, message: "Couldn't update task file: \(error.localizedDescription)")
    }
  }

  // MARK: Task notes (per-task scratchpad, persisted)

  func taskNotes(for task: FocusTask) -> String {
    allNotes()[noteKey(for: task)] ?? ""
  }

  func setTaskNotes(_ notes: String, for task: FocusTask) {
    var store = allNotes()
    let key = noteKey(for: task)
    if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      store.removeValue(forKey: key)
    } else {
      store[key] = notes
    }
    userDefaults.set(store, forKey: taskNotesKey)
  }

  private func allNotes() -> [String: String] {
    userDefaults.dictionary(forKey: taskNotesKey) as? [String: String] ?? [:]
  }

  private func noteKey(for task: FocusTask) -> String {
    let source = taskList?.sourceURL.path ?? "?"
    return "\(source)::\(task.title)"
  }

  // MARK: Task files & commands

  /// How a task file reference resolves against the indexed project files.
  func resolveTaskPath(_ relativePath: String) -> PathResolver.Resolution {
    PathResolver.resolve(relativePath, in: fileIndex)
  }

  /// Whether a task file reference points at something that already exists
  /// (indexed or on disk). Drives the open vs. "Create & open" affordance.
  func taskFileExists(_ relativePath: String) -> Bool {
    switch resolveTaskPath(relativePath) {
    case .single, .multiple:
      return true
    case .missing(let path):
      guard let project else { return false }
      return PathResolver.fileExists(relativePath: path, root: project.url)
    }
  }

  /// Whether the reference is a glob / matches several files (shown distinctly).
  func isGlobPath(_ relativePath: String) -> Bool {
    PathResolver.isGlob(relativePath)
  }

  /// Opens a task's file reference. Exact paths open directly; globs / ambiguous
  /// refs open the picker scoped to the matches; a path that doesn't exist yet
  /// is scaffolded (never a silent dead-end).
  func openProjectFile(relativePath: String) {
    switch resolveTaskPath(relativePath) {
    case .single(let file):
      openFile(file)
    case .multiple(let files):
      pendingFileMatches = files
      isQuickOpenPresented = true
    case .missing(let path):
      if let project, PathResolver.fileExists(relativePath: path, root: project.url) {
        openFile(url: project.url.appendingPathComponent(path))
      } else {
        // Don't scaffold on navigation — open a draft; it's written on save.
        openDraftFile(relativePath: path)
      }
    }
  }

  /// Opens a not-yet-existing task file as an empty draft in the editor WITHOUT
  /// writing anything to disk. Clicking a "new" file chip should let you look at
  /// and start the file — not litter the repo with empty files. The file is
  /// created on disk only when you save (⌘S) or type it out and save.
  func openDraftFile(relativePath: String) {
    guard let project else { return }
    let trimmed = relativePath.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, !PathResolver.isGlob(trimmed) else { return }
    if isDirty { saveFile() }
    let url = project.url.appendingPathComponent(trimmed)
    // If it exists (e.g. created since the last index), just open it for real.
    if FileManager.default.fileExists(atPath: url.path) {
      openFile(url: url)
      return
    }
    openFileURL = url
    editorText = ""
    savedText = ""
    isDraftFile = true
  }

  /// Creates `relativePath` (and any intermediate directories) as an empty file,
  /// opens it, and reindexes so the picker sees it. Wired to "Create & open".
  func createAndOpenFile(relativePath: String) {
    guard let project else { return }
    let trimmed = relativePath.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, !PathResolver.isGlob(trimmed) else {
      banner = Banner(kind: .info, message: "Pick a concrete file to create (got: \(relativePath)).")
      return
    }
    let url = project.url.appendingPathComponent(trimmed)
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      if !FileManager.default.fileExists(atPath: url.path) {
        try Data().write(to: url)
      }
      openFile(url: url)
      reindexFiles()
      banner = Banner(kind: .success, message: "Created \(trimmed)")
    } catch {
      banner = Banner(kind: .error, message: "Couldn't create \(trimmed): \(error.localizedDescription)")
    }
  }

  /// Opens the current task's primary navigation file — the next step's file if
  /// it has one, else the task's first file. The "tasks navigate you" action.
  func openPrimaryTaskFile() {
    guard let task = currentTask else { return }
    guard let first = task.navFiles.first else {
      banner = Banner(kind: .info, message: "This task lists no files.")
      return
    }
    openProjectFile(relativePath: first.path)
  }

  /// Auto-opens the current step's primary file when the setting is on and the
  /// target changed. Only opens files that already exist (won't scaffold
  /// without an explicit click). Called by the header on task/step changes.
  func autoOpenStepFileIfNeeded() {
    guard autoOpenStepFile, let first = currentTask?.navFiles.first else { return }
    guard first.path != lastAutoOpenedPath else { return }
    lastAutoOpenedPath = first.path
    guard taskFileExists(first.path), !isGlobPath(first.path) else { return }
    openProjectFile(relativePath: first.path)
  }

  /// Runs a task's command in the integrated terminal, opening it if collapsed.
  func runTaskCommand(_ command: String) {
    isTerminalExpanded = true
    terminal.run(command)
  }

  // MARK: Expand task with AI

  /// Rewrites the current (terse) task into a structured, repo-grounded plan and
  /// saves it back into the source markdown.
  func expandCurrentTask() {
    guard let task = currentTask else { return }
    guard !isExpandingTask else { return }
    guard hasAnyKeyConfigured else {
      banner = Banner(kind: .error, message: "Add an API key in Settings to expand a task with AI.")
      isSettingsPresented = true
      return
    }
    guard let list = taskList else { return }

    let context = TaskExpansionService.Context(
      projectName: project?.name ?? "project",
      taskTitle: task.title,
      existingDetail: task.details ?? "",
      openFilePath: openFileURL.flatMap(relativePath(of:)),
      candidateFiles: TaskExpansionService.candidateFiles(for: task.title, in: fileIndex)
    )
    let taskLineIndex = task.lineIndex
    let baseIndent = taskMarkdown
      .components(separatedBy: "\n")[taskLineIndex]
      .prefix { $0 == " " || $0 == "\t" }
      .count

    // Keep the user's checked-off steps checked across a re-expand, matched by
    // normalized text (the AI may reword, so this is best-effort — but it means
    // enriching a task in progress doesn't silently wipe your progress).
    let normalizeStep: (String) -> String = {
      $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let completedStepTexts = Set(
      task.steps.filter { $0.isCheckable && $0.isDone }.map { normalizeStep($0.text) }
    )
    // Fall back to the existing Why / Prerequisites if the model returns blanks,
    // so enriching never loses context the task already had.
    let existingWhy = task.why
    let existingPrereq = task.prerequisites

    isExpandingTask = true
    banner = nil

    Task {
      do {
        let plan = try await taskExpander.expand(context)
        let why = plan.why.isEmpty ? existingWhy : plan.why
        let prerequisites = plan.prerequisites.isEmpty ? existingPrereq : plan.prerequisites
        let block = TaskMarkdownParser.renderBlock(
          baseIndent: baseIndent,
          goal: plan.goal,
          why: why,
          prerequisites: prerequisites,
          files: plan.files,
          commands: plan.commands,
          steps: plan.steps.map {
            TaskMarkdownParser.RenderStep(
              text: $0.text,
              files: $0.files,
              done: completedStepTexts.contains(normalizeStep($0.text))
            )
          },
          doneWhen: plan.doneWhen
        )
        let updated = TaskMarkdownParser.replaceDetailBlock(
          taskLineIndex: taskLineIndex,
          with: block,
          in: taskMarkdown
        )
        try updated.write(to: list.sourceURL, atomically: true, encoding: .utf8)
        taskMarkdown = updated
        taskList = TaskMarkdownParser.parse(updated, sourceURL: list.sourceURL)
        isExpandingTask = false
        banner = Banner(kind: .success, message: "Task expanded into a step-by-step plan.")
      } catch {
        isExpandingTask = false
        banner = Banner(kind: .error, message: errorMessage(error))
      }
    }
  }

  private func relativePath(of url: URL) -> String? {
    guard let project else { return nil }
    let root = project.url.standardizedFileURL.path
    let full = url.standardizedFileURL.path
    guard full.hasPrefix(root + "/") else { return nil }
    return String(full.dropFirst(root.count + 1))
  }

  // MARK: Update task with AI (the "living task list" loop)

  /// A staged task revision awaiting the user's Accept / Discard — the task
  /// equivalent of `PendingInlineEdit`. Holds both what to show in review
  /// (`originalMarkdown` vs `proposedMarkdown`) and what Accept needs to apply
  /// the change losslessly (`taskLineIndex`, `proposedBlock`, `appendTitle`).
  struct PendingTaskUpdate: Identifiable, Equatable {
    let id = UUID()
    let mode: TaskUpdateService.Mode
    /// The anchor task's line index in the source markdown.
    let taskLineIndex: Int
    /// The anchor task's title, used to re-pin after a revise.
    let anchorTitle: String
    /// The new task's title (for `append`).
    let appendTitle: String
    /// The rendered, indented detail block to splice in.
    let proposedBlock: String
    /// The current task's markdown (title + block), shown on the left in review.
    let originalMarkdown: String
    /// The proposed task's markdown (title + block), shown on the right.
    let proposedMarkdown: String
    /// The model's one-line summary of what changed.
    let summary: String
  }

  /// Runs the prompt-driven task update: takes the user's instruction, embeds
  /// the contents of the files this task already references as grounding
  /// (optionally plus an editor selection the user explicitly attached), asks
  /// the large model to revise the current task or propose a follow-up, and
  /// stages the result for review — never writing until the user Accepts.
  func requestTaskUpdate(instruction: String, attachSelection: Bool = false) {
    let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    guard let task = currentTask else {
      banner = Banner(kind: .info, message: "No current task to update.")
      return
    }
    guard !isUpdatingTask else { return }
    guard hasAnyKeyConfigured else {
      banner = Banner(kind: .error, message: "Add an API key in Settings to update a task with AI.")
      isSettingsPresented = true
      return
    }
    guard let list = taskList else { return }

    // Snapshot the attached selection at call time (opt-in only) so a moving
    // cursor can't shift an in-flight request's context.
    var attachedSelection: TaskUpdateService.FileContext?
    if attachSelection,
       editorBridge.hasExplicitSelection,
       let selection = editorBridge.currentSelection(),
       !selection.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let path = openFileURL.flatMap(relativePath(of:)) ?? openFileURL?.lastPathComponent ?? "selection"
      attachedSelection = TaskUpdateService.FileContext(path: path, content: selection.text)
    }

    let taskLineIndex = task.lineIndex
    let baseIndent = taskMarkdown
      .components(separatedBy: "\n")[taskLineIndex]
      .prefix { $0 == " " || $0 == "\t" }
      .count
    let siblingTitles = list.tasks
      .filter { $0.lineIndex != taskLineIndex }
      .map(\.title)

    let context = TaskUpdateService.Context(
      projectName: project?.name ?? "project",
      taskTitle: task.title,
      currentBlock: task.details ?? "",
      instruction: trimmed,
      taskFiles: taskFileContexts(for: task),
      attachedSelection: attachedSelection,
      siblingTitles: siblingTitles,
      candidateFiles: TaskExpansionService.candidateFiles(for: task.title, in: fileIndex)
    )

    // Keep the user's checked-off steps checked across a revise, matched by
    // normalized text (same best-effort approach as `expandCurrentTask`).
    let normalizeStep: (String) -> String = {
      $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let completedStepTexts = Set(
      task.steps.filter { $0.isCheckable && $0.isDone }.map { normalizeStep($0.text) }
    )
    let existingWhy = task.why
    let existingPrereq = task.prerequisites
    let originalMarkdown = taskMarkdownSnippet(for: task, in: taskMarkdown)
    let anchorTitle = task.title
    let anchorIsDone = task.isDone

    isUpdatingTask = true
    banner = nil

    Task {
      do {
        let revision = try await taskUpdater.update(context)
        let why = revision.why.isEmpty ? (existingWhy ?? "") : revision.why
        let prerequisites = revision.prerequisites.isEmpty
          ? (existingPrereq ?? "")
          : revision.prerequisites
        let steps = revision.steps.map { step -> TaskMarkdownParser.RenderStep in
          // Completion is manual (UI only). We just carry the user's existing
          // checked-off steps across a revise so their progress isn't wiped; an
          // appended (new) task starts fresh.
          let done = revision.mode == .revise
            && completedStepTexts.contains(normalizeStep(step.text))
          return TaskMarkdownParser.RenderStep(text: step.text, files: step.files, done: done)
        }
        let block = TaskMarkdownParser.renderBlock(
          baseIndent: baseIndent,
          goal: revision.goal.isEmpty ? nil : revision.goal,
          why: why.isEmpty ? nil : why,
          prerequisites: prerequisites.isEmpty ? nil : prerequisites,
          files: revision.files,
          commands: revision.commands,
          steps: steps,
          doneWhen: revision.doneWhen
        )
        let appendTitle = revision.title.isEmpty ? anchorTitle : revision.title
        let indentPrefix = String(repeating: " ", count: baseIndent)
        let proposedTitleLine: String
        switch revision.mode {
        case .revise:
          proposedTitleLine = "\(indentPrefix)- [\(anchorIsDone ? "x" : " ")] \(anchorTitle)"
        case .append:
          proposedTitleLine = "\(indentPrefix)- [ ] \(appendTitle)"
        }
        let proposedMarkdown = block.isEmpty
          ? proposedTitleLine
          : "\(proposedTitleLine)\n\(block)"

        isUpdatingTask = false
        pendingTaskUpdate = PendingTaskUpdate(
          mode: revision.mode,
          taskLineIndex: taskLineIndex,
          anchorTitle: anchorTitle,
          appendTitle: appendTitle,
          proposedBlock: block,
          originalMarkdown: revision.mode == .revise ? originalMarkdown : "",
          proposedMarkdown: proposedMarkdown,
          summary: revision.summary
        )
      } catch {
        isUpdatingTask = false
        banner = Banner(kind: .error, message: errorMessage(error))
      }
    }
  }

  /// Applies the staged task update losslessly, writes it back to the source
  /// markdown, and reparses — routing to `replaceDetailBlock` (revise) or
  /// `insertTask` (append), exactly like `expandCurrentTask` saves its work.
  func acceptTaskUpdate() {
    guard let pending = pendingTaskUpdate, let list = taskList else { return }
    let updated: String
    switch pending.mode {
    case .revise:
      updated = TaskMarkdownParser.replaceDetailBlock(
        taskLineIndex: pending.taskLineIndex,
        with: pending.proposedBlock,
        in: taskMarkdown
      )
    case .append:
      updated = TaskMarkdownParser.insertTask(
        afterTaskLineIndex: pending.taskLineIndex,
        title: pending.appendTitle,
        block: pending.proposedBlock,
        in: taskMarkdown
      )
    }
    pendingTaskUpdate = nil
    guard updated != taskMarkdown else {
      banner = Banner(kind: .info, message: "No change to apply.")
      return
    }
    do {
      try updated.write(to: list.sourceURL, atomically: true, encoding: .utf8)
      taskMarkdown = updated
      taskList = TaskMarkdownParser.parse(updated, sourceURL: list.sourceURL)
      // Keep focus on the revised task (its title is unchanged by a revise).
      if pending.mode == .revise {
        pinnedTaskTitle = pending.anchorTitle
      }
      lastTaskUpdateSummary = pending.summary.isEmpty ? nil : pending.summary
      banner = Banner(
        kind: .success,
        message: pending.mode == .revise ? "Task updated." : "Added a follow-up task."
      )
    } catch {
      banner = Banner(kind: .error, message: "Couldn't update task file: \(error.localizedDescription)")
    }
  }

  /// Discards the staged task update, leaving the source file untouched.
  func discardTaskUpdate() {
    pendingTaskUpdate = nil
  }

  /// The markdown of a task (its title line plus its indented detail block) as
  /// it currently appears in `markdown` — the "before" side of the review diff.
  private func taskMarkdownSnippet(for task: FocusTask, in markdown: String) -> String {
    let lines = markdown.components(separatedBy: "\n")
    guard lines.indices.contains(task.lineIndex) else { return "" }
    var result = [lines[task.lineIndex]]
    for index in task.detailLineRange where lines.indices.contains(index) {
      result.append(lines[index])
    }
    return result.joined(separator: "\n")
  }

  /// The relative paths of the (existing, unambiguous) files a task references —
  /// step files first, then task-level files, deduped and capped. This is the
  /// context a task update embeds; the bar shows it so the user knows what's
  /// being sent.
  func taskUpdateContextPaths(for task: FocusTask, limit: Int = 4) -> [String] {
    var seen = Set<String>()
    var ordered: [String] = []
    for step in task.steps {
      for file in step.files where seen.insert(file.path).inserted {
        ordered.append(file.path)
      }
    }
    for file in task.files where seen.insert(file.path).inserted {
      ordered.append(file.path)
    }

    var paths: [String] = []
    for path in ordered {
      guard paths.count < limit else { break }
      guard case .single(let file) = resolveTaskPath(path) else { continue }
      paths.append(file.relativePath)
    }
    return paths
  }

  /// The referenced files this task update will embed, for display in the bar.
  var taskUpdateContextFiles: [String] {
    guard let task = currentTask else { return [] }
    return taskUpdateContextPaths(for: task)
  }

  /// A short label for the editor's current highlight (e.g. "client.ts · 12
  /// lines"), or `nil` when nothing is selected. The task-update bar uses this
  /// to offer an opt-in "Attach selection" button — highlighting is only ever
  /// sent as context when the user explicitly clicks to attach it.
  var editorSelectionSummary: String? {
    guard editorBridge.hasExplicitSelection,
          let selection = editorBridge.currentSelection(),
          !selection.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    let name = openFileURL?.lastPathComponent ?? "selection"
    let lineCount = selection.text.components(separatedBy: "\n").count
    return "\(name) · \(lineCount) line\(lineCount == 1 ? "" : "s")"
  }

  /// Reads the contents of a task's referenced files (bounded per file and in
  /// count) so the model can ground the revision in real code — replacing the
  /// old manual "select code in the editor" context.
  private func taskFileContexts(
    for task: FocusTask,
    limit: Int = 4,
    maxChars: Int = 4000
  ) -> [TaskUpdateService.FileContext] {
    taskUpdateContextPaths(for: task, limit: limit).compactMap { path in
      guard case .single(let file) = resolveTaskPath(path),
            let text = try? String(contentsOf: file.url, encoding: .utf8) else {
        return nil
      }
      return TaskUpdateService.FileContext(
        path: file.relativePath,
        content: String(text.prefix(maxChars))
      )
    }
  }

  // MARK: Starter task list

  /// Writes a starter task list (in the new structured format) into the project
  /// and loads it, so the workflow + format are discoverable from an empty start.
  func createStarterTaskList() {
    guard let project else {
      banner = Banner(kind: .info, message: "Open a project first.")
      return
    }
    let url = project.url.appendingPathComponent("TASKS.md")
    if !FileManager.default.fileExists(atPath: url.path) {
      do {
        try Self.starterTaskList.write(to: url, atomically: true, encoding: .utf8)
      } catch {
        banner = Banner(kind: .error, message: "Couldn't create TASKS.md: \(error.localizedDescription)")
        return
      }
    }
    loadTaskList(from: url)
    banner = Banner(kind: .success, message: "Created TASKS.md — edit it, or expand a task with AI.")
  }

  static let starterTaskList = """
    # Tasks

    fcode reads any markdown checklist. Each `- [ ]` is a task; the indented
    block beneath it becomes a structured, actionable plan. Sections fcode
    understands: Goal, Files, Commands, Steps, Done when, Notes.

    - [ ] My first task — replace this with what you're actually doing
      Goal: one sentence describing what to accomplish and why.
      Files:
        - path/to/a/file.ext — why this file matters
      Commands:
        - echo "runs in the project terminal with one click"
      Steps:
        - [ ] the very next concrete action
        - [ ] the action after that
      Done when:
        - [ ] the result you can verify
        - [ ] tests / build are green

    - [ ] A terse task with no plan yet
      Tip: pin this task, then press "Expand with AI" to turn it into the
      structured form above, grounded in this repo.
    """

  // MARK: Editor

  func openFile(_ file: QuickOpenFile) {
    openFile(url: file.url)
  }

  func openFile(url: URL) {
    if isDirty {
      saveFile()
    }
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      banner = Banner(kind: .error, message: "Couldn't open \(url.lastPathComponent).")
      return
    }
    openFileURL = url
    editorText = text
    savedText = text
    isDraftFile = false
    if let project {
      userDefaults.set(url.path, forKey: openFileKey(for: project))
    }
    recordRecentFile(url: url)
  }

  private func recordRecentFile(url: URL) {
    let relative = relativePath(of: url) ?? url.lastPathComponent
    let entry = QuickOpenFile(url: url, relativePath: relative)
    recentFiles.removeAll { $0.url == url }
    recentFiles.insert(entry, at: 0)
    if recentFiles.count > 8 {
      recentFiles = Array(recentFiles.prefix(8))
    }
  }

  private func restoreLastOpenFile() {
    guard let project else { return }
    let path = userDefaults.string(forKey: openFileKey(for: project))
    let url = path.map { URL(fileURLWithPath: $0) }
    if let url,
       FileManager.default.fileExists(atPath: url.path),
       url.path.hasPrefix(project.url.standardizedFileURL.path) {
      openFile(url: url)
      return
    }
    // No file for this project — don't leave the previous project's file open.
    clearEditor()
  }

  func saveFile() {
    guard let url = openFileURL, isDirty else {
      return
    }
    do {
      // A draft's parent dirs may not exist yet — create them on first save.
      if isDraftFile {
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
      }
      try editorText.write(to: url, atomically: true, encoding: .utf8)
      savedText = editorText
      if isDraftFile {
        isDraftFile = false
        recordRecentFile(url: url)
        reindexFiles()
      }
    } catch {
      banner = Banner(kind: .error, message: "Save failed: \(error.localizedDescription)")
    }
  }

  // MARK: Inline AI

  func triggerInlineAI() {
    guard openFileURL != nil else {
      banner = Banner(kind: .info, message: "Open a file first, then select a comment or pseudo-code.")
      return
    }
    guard aiState == .idle else {
      return
    }
    // Don't re-trigger while a whole-file solve is running or a typing session is
    // already active — that was the "froze / double processing" glitch.
    guard !isSolvingTask, typingExercise == nil else {
      return
    }
    let hasSelection = editorBridge.hasExplicitSelection
    let selection = editorBridge.currentSelection()
    let selectedText = selection?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let wholeFile = selection.map {
      $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
        == $0.fullText.trimmingCharacters(in: .whitespacesAndNewlines)
    } ?? false
    // No real highlight (just a caret) or the whole file highlighted → don't
    // fill line-by-line; let the AI work out the change to the entire file so
    // you type just the diffs. Both should behave the same. (A bare caret used
    // to silently expand to its line and get filled → "no change needed".)
    guard hasSelection, !wholeFile, let selection, !selectedText.isEmpty else {
      if currentTask != nil {
        startTypingTask()
      } else {
        banner = Banner(
          kind: .info,
          message: "Select a comment or pseudo-code to fill in, or pin a task to complete the whole file."
        )
      }
      return
    }
    guard hasAnyKeyConfigured else {
      banner = Banner(kind: .error, message: "Add an API key in Settings to use inline AI.")
      isSettingsPresented = true
      return
    }

    let fileName = openFileURL?.lastPathComponent ?? "untitled"
    let context = makeContext(from: selection, fileName: fileName)
    let range = selection.range
    let original = selection.text

    aiState = .generating
    banner = nil

    Task {
      do {
        let code = try await inlineAI.generate(context)
        aiState = .idle
        // A no-op result means the selection was already complete code (not a
        // comment / pseudo-code) — tell the user rather than showing an
        // identical, confusing diff.
        let normalize: (String) -> String = {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if normalize(code) == normalize(original) {
          banner = Banner(
            kind: .info,
            message: "No change — that's already code. Use “Type out task” for the whole step."
          )
          return
        }
        // Don't overwrite blindly — stage the change for review.
        pendingInlineEdit = PendingInlineEdit(
          range: range,
          original: original,
          generated: code,
          fileName: fileName
        )
      } catch {
        aiState = .idle
        banner = Banner(kind: .error, message: errorMessage(error))
      }
    }
  }

  /// A staged inline-AI edit awaiting the user's accept / discard.
  struct PendingInlineEdit: Equatable, Identifiable {
    let id = UUID()
    let range: NSRange
    let original: String
    let generated: String
    let fileName: String
  }

  @Published var pendingInlineEdit: PendingInlineEdit?

  func acceptInlineEdit() {
    guard let edit = pendingInlineEdit else { return }
    editorBridge.replace(range: edit.range, with: edit.generated)
    pendingInlineEdit = nil
    banner = Banner(kind: .success, message: "Applied AI edit. Press ⌘Z to undo.")
  }

  func discardInlineEdit() {
    pendingInlineEdit = nil
  }

  // MARK: Guided typing ("type it yourself")

  /// A chunk of text being typed out by hand in the editor: the target is shown
  /// greyed and you trace over it. The document always holds the correct text,
  /// so the file stays correct while mistakes only affect the accuracy stat. The
  /// target can be a whole file or just an AI-generated snippet.
  struct TypingExercise: Identifiable, Equatable {
    let id = UUID()
    let range: NSRange
    let target: String
    let fileName: String
  }

  @Published var typingExercise: TypingExercise?
  /// Live stats while a typing session is running (drives the HUD).
  @Published var typingProgress: EditorTypingSession.Progress?
  @Published var isTypingStatsPresented = false
  /// True while the AI is computing a task's change (before typing can start).
  @Published private(set) var isSolvingTask = false
  private lazy var typingStats = TypingStatsStore(userDefaults: userDefaults)

  /// Reachable for the stats view; reads the persisted typing history.
  var typingStatsStore: TypingStatsStore { typingStats }

  /// Type out the entire open file as a practice exercise — no selection, no AI.
  /// The whole file greys out and you retype it to learn the system by hand.
  func startTypingFile() {
    guard openFileURL != nil else {
      banner = Banner(kind: .info, message: "Open a file first to type it out.")
      return
    }
    let text = editorText
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      banner = Banner(kind: .info, message: "This file is empty — nothing to type.")
      return
    }
    let range = NSRange(location: 0, length: (text as NSString).length)
    beginTyping(range: range, target: text, fileName: openFileURL?.lastPathComponent ?? "untitled")
  }

  /// The headline "type out the task" action: the AI solves the current task by
  /// editing the task's file, then you type the change in yourself. It opens
  /// (or scaffolds) the task's file, asks the model for the file's new contents,
  /// and starts a typing session in which only the *new* lines are greyed for
  /// you to type — unchanged code stays put.
  func startTypingTask() {
    guard typingExercise == nil, !isSolvingTask else { return }
    guard let task = currentTask else {
      banner = Banner(kind: .info, message: "No current task to type out.")
      return
    }
    guard let project else { return }
    guard let firstFile = task.navFiles.first else {
      banner = Banner(
        kind: .info,
        message: "This task lists no file to edit. Add a file to the step (e.g. `→ path/to/file`)."
      )
      return
    }
    guard hasAnyKeyConfigured else {
      banner = Banner(kind: .error, message: "Add an API key in Settings to type out a task.")
      isSettingsPresented = true
      return
    }
    if case .multiple = resolveTaskPath(firstFile.path) {
      openProjectFile(relativePath: firstFile.path)
      banner = Banner(
        kind: .info,
        message: "This step points at several files — open the one you want, then type it out."
      )
      return
    }
    if isGlobPath(firstFile.path) {
      openProjectFile(relativePath: firstFile.path)
      banner = Banner(
        kind: .info,
        message: "This step points at several files — open the one you want, then type it out."
      )
      return
    }

    // Make sure the task's file is the one on screen (scaffolding it if new).
    openProjectFile(relativePath: firstFile.path)
    guard let url = openFileURL else { return }
    let current = editorText
    let fileName = url.lastPathComponent
    let path = relativePath(of: url) ?? fileName

    // "Type out" asks the model for the file's COMPLETE new contents and diffs
    // it, so it can't handle a file bigger than the model can re-emit — a large
    // file gets truncated and the diff greys a bogus deletion. Refuse politely
    // and point at Fill Selection (which works on a small region) instead.
    if current.count > Self.maxSolveFileChars {
      banner = Banner(
        kind: .info,
        message: "“\(fileName)” is too large to type out whole. Select the part you're changing and use Fill Selection (⌘↩) instead."
      )
      return
    }

    isSolvingTask = true
    banner = Banner(kind: .info, message: "Working out this step of “\(task.title)”…")

    let context = TaskSolveService.Context(
      projectName: project.name,
      taskTitle: task.title,
      taskDetail: solveStepDetail(for: task),
      filePath: path,
      language: InlineAIService.languageHint(for: fileName),
      currentContent: current,
      referencedFiles: solveFileContexts(for: task, excludingPath: path),
      candidateFiles: TaskExpansionService.candidateFiles(for: task.title, in: fileIndex)
    )

    Task {
      do {
        let newContent = try await taskSolver.solve(context)
        isSolvingTask = false
        beginTypingTaskSession(oldContent: current, newContent: newContent, fileName: fileName)
      } catch {
        isSolvingTask = false
        banner = Banner(kind: .error, message: errorMessage(error))
      }
    }
  }

  /// Starts a diff-driven typing session: only the lines the AI added/changed
  /// are greyed for the user to type; everything else is committed immediately.
  private func beginTypingTaskSession(oldContent: String, newContent: String, fileName: String) {
    guard openFileURL != nil else { return }
    let built = TaskSolveService.typeableMask(old: editorText, new: newContent)
    guard built.mask.contains(true) else {
      banner = Banner(
        kind: .info,
        message: "The AI didn't produce any new changes to type for this task."
      )
      return
    }
    let replaceRange = NSRange(location: 0, length: (editorText as NSString).length)
    beginTyping(
      replaceRange: replaceRange,
      fullText: built.fullText,
      typeableMask: built.mask,
      fileName: fileName
    )
  }

  /// The largest file "type out task" will attempt. The solver returns the
  /// file's complete new contents, so a file the model can't fully re-emit
  /// gets truncated; refusing above this keeps the diff honest. ~12k chars is
  /// roughly 3k tokens, well under the solver's output budget with room for the
  /// added lines.
  static let maxSolveFileChars = 12_000

  /// Renders the task's goal plus the SINGLE current step as plain-text guidance
  /// for the solver — scoped to the subsection you're on, not the whole task, so
  /// "type out" does one step at a time (matching fcode's per-step UI). Falls
  /// back to the goal/details only when the task carries no structured steps.
  private func solveStepDetail(for task: FocusTask) -> String {
    var lines: [String] = []
    if let goal = task.goal, !goal.isEmpty {
      lines.append("Overall task goal (context only): \(goal)")
    }
    if let step = task.nextStep {
      lines.append("")
      lines.append("Implement ONLY this step now — not the rest of the task:")
      lines.append("- \(step.text)")
    } else if !task.steps.isEmpty {
      // Steps exist but are all checked off — nothing specific left; make the
      // goal fully true using whatever detail the task carries.
      if let details = task.details, !details.isEmpty {
        lines.append("")
        lines.append(details)
      }
    } else if let details = task.details, !details.isEmpty {
      lines.append(details)
    }
    return lines.joined(separator: "\n")
  }

  /// Reads the contents of the OTHER files this task references (excluding the
  /// file being edited), capped in count and size, so the solver can match
  /// their real APIs instead of guessing signatures. Mirrors
  /// `taskFileContexts` used by the task-update loop.
  private func solveFileContexts(
    for task: FocusTask,
    excludingPath targetPath: String,
    limit: Int = 3,
    maxChars: Int = 4000
  ) -> [TaskSolveService.FileContext] {
    var result: [TaskSolveService.FileContext] = []
    for path in taskUpdateContextPaths(for: task, limit: limit + 1) {
      guard result.count < limit else { break }
      guard case .single(let file) = resolveTaskPath(path) else { continue }
      guard file.relativePath != targetPath else { continue }
      guard let text = try? String(contentsOf: file.url, encoding: .utf8) else { continue }
      result.append(
        TaskSolveService.FileContext(
          path: file.relativePath,
          content: String(text.prefix(maxChars))
        )
      )
    }
    return result
  }

  /// Turns the staged inline edit into an in-editor guided-typing session.
  func startTypingEdit() {
    guard let edit = pendingInlineEdit else { return }
    pendingInlineEdit = nil
    beginTyping(range: edit.range, target: edit.generated, fileName: edit.fileName)
  }

  private func beginTyping(range: NSRange, target: String, fileName: String) {
    let mask = Array(repeating: true, count: target.count)
    beginTyping(replaceRange: range, fullText: target, typeableMask: mask, fileName: fileName)
  }

  /// Core entry point: greys the `typeableMask`-flagged characters of `fullText`
  /// (which replaces `replaceRange`) for the user to type. Whole-file / snippet
  /// sessions pass an all-true mask; task sessions pass a diff mask so only the
  /// new changes are typed.
  private func beginTyping(
    replaceRange: NSRange,
    fullText: String,
    typeableMask: [Bool],
    fileName: String
  ) {
    guard typingExercise == nil else { return }
    typingExercise = TypingExercise(range: replaceRange, target: fullText, fileName: fileName)
    typingProgress = EditorTypingSession.Progress(wpm: 0, accuracy: 1, progress: 0, reachedEnd: false)
    // Defer so any presenting sheet finishes dismissing before we take focus.
    DispatchQueue.main.async { [weak self] in
      self?.editorBridge.beginTypingSession(
        replaceRange: replaceRange,
        fullText: fullText,
        typeableMask: typeableMask,
        onChange: { [weak self] progress in
          self?.typingProgress = progress
        },
        onFinish: { [weak self] session in
          self?.completeTypingSession(session)
        }
      )
    }
  }

  /// Finishes the running session early, recording what's been typed so far.
  func finishTypingSession() {
    editorBridge.finishTypingSession()
  }

  /// Abandons the typing session, restoring the original selection text.
  func cancelTypingEdit() {
    editorBridge.cancelTypingSession()
    typingExercise = nil
    typingProgress = nil
  }

  /// Records the finished session. The editor already holds the correct text.
  private func completeTypingSession(_ session: TypingSession) {
    typingStats.record(session)
    typingExercise = nil
    typingProgress = nil
    banner = Banner(
      kind: .success,
      message: "Typed it · \(Int(session.wpm.rounded())) WPM, \(Int((session.accuracy * 100).rounded()))% accuracy."
    )
  }

  private func makeContext(
    from selection: EditorBridge.Selection,
    fileName: String
  ) -> InlineAIService.Context {
    let nsFull = selection.fullText as NSString
    let beforeRange = NSRange(location: 0, length: selection.range.location)
    let afterStart = selection.range.location + selection.range.length
    let afterRange = NSRange(location: afterStart, length: nsFull.length - afterStart)

    let before = String(nsFull.substring(with: beforeRange).suffix(2000))
    let after = String(nsFull.substring(with: afterRange).prefix(2000))

    return InlineAIService.Context(
      fileName: fileName,
      languageHint: InlineAIService.languageHint(for: fileName),
      before: before,
      selection: selection.text,
      after: after,
      intent: currentTaskIntent
    )
  }

  /// A short description of what the user is working on right now, fed to the
  /// inline fill so it produces code that fits the current task/step — not just
  /// whatever the selected text literally says.
  private var currentTaskIntent: String? {
    guard let task = currentTask else { return nil }
    var parts = ["Task: \(task.title)"]
    if let goal = task.summary { parts.append("Goal: \(goal)") }
    if let step = task.nextStep?.text { parts.append("Current step: \(step)") }
    return parts.joined(separator: "\n")
  }

  private func errorMessage(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
  }

  // MARK: Terminal

  func toggleTerminal() {
    isTerminalExpanded.toggle()
  }

  /// Opens/closes the full-height task sidebar on the left so the editor can
  /// take the whole width when you don't need the task in view.
  func toggleTaskPanel() {
    isTaskPanelOpen.toggle()
  }

  // MARK: Settings

  func saveAPIKey(_ key: String, for provider: LLMProvider) {
    do {
      try secretStore.setSecret(key.isEmpty ? nil : key, for: provider.secretAccount)
    } catch {
      banner = Banner(kind: .error, message: "Couldn't save key: \(error.localizedDescription)")
    }
    objectWillChange.send()
  }

  func currentAPIKey(for provider: LLMProvider) -> String {
    ((try? secretStore.secret(for: provider.secretAccount)) ?? nil) ?? ""
  }
}
