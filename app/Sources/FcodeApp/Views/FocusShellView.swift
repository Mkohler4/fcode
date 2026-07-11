import SwiftUI

/// The whole app, in one screen: the current task pinned on top, one focused
/// editor in the middle, and a collapsible terminal at the bottom. No file
/// tree, no panels — just the thing you're doing.
struct FocusShellView: View {
  @ObservedObject var workspace: WorkspaceModel

  var body: some View {
    ZStack {
      BrandColors.backgroundPrimary.ignoresSafeArea()

      if workspace.project == nil {
        welcome
      } else {
        focusedLayout
      }

      if let banner = workspace.banner {
        bannerView(banner)
      }
    }
    .overlay {
      if workspace.isQuickOpenPresented {
        quickOpenOverlay
      }
    }
    .sheet(isPresented: $workspace.isSettingsPresented) {
      SettingsView(workspace: workspace) {
        workspace.isSettingsPresented = false
      }
      .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $workspace.isTaskFormatHelpPresented) {
      TaskFormatHelpView(workspace: workspace) {
        workspace.isTaskFormatHelpPresented = false
      }
      .preferredColorScheme(.dark)
    }
    .sheet(item: $workspace.pendingInlineEdit) { edit in
      InlineEditReviewView(workspace: workspace, edit: edit)
        .preferredColorScheme(.dark)
    }
    .sheet(item: $workspace.pendingTaskUpdate) { update in
      TaskUpdateReviewView(workspace: workspace, update: update)
        .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $workspace.isTypingStatsPresented) {
      TypingStatsView(workspace: workspace) {
        workspace.isTypingStatsPresented = false
      }
      .preferredColorScheme(.dark)
    }
    .onAppear {
      workspace.onLaunch()
    }
  }

  // MARK: Focused layout

  /// A full-height task sidebar on the left (open/closed), with the editor above
  /// the terminal on the right. The task can be closed so the code gets the
  /// whole width when you don't need it.
  private var focusedLayout: some View {
    VStack(spacing: 0) {
      topBar
      hairline
      HStack(spacing: 0) {
        taskSidebar
        vHairline
        editorColumn
      }
    }
  }

  @ViewBuilder
  private var taskSidebar: some View {
    if workspace.isTaskPanelOpen {
      SidebarView(workspace: workspace)
        .frame(width: 460)
    } else {
      collapsedTaskStrip
    }
  }

  private var editorColumn: some View {
    VStack(spacing: 0) {
      editorPane
      hairline
      TerminalView(workspace: workspace, terminal: workspace.terminal)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  /// When the task is closed it shrinks to a slim full-height reopen strip.
  private var collapsedTaskStrip: some View {
    Button {
      workspace.toggleTaskPanel()
    } label: {
      VStack(spacing: BrandMetrics.Spacing.sm) {
        Image(systemName: "chevron.right")
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textSecondary)
        Image(systemName: "scope")
          .foregroundStyle(BrandColors.accent)
      }
      .frame(width: 40)
      .frame(maxHeight: .infinity)
      .padding(.vertical, BrandMetrics.Spacing.sm)
      .background(BrandColors.backgroundSecondary)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help("Open the task panel")
  }

  /// A 1px separator in the brand's line color — the only thing dividing panels
  /// now that the boxes/borders are gone.
  private var hairline: some View {
    Rectangle()
      .fill(BrandColors.separator)
      .frame(height: 1)
  }

  /// Vertical hairline for splitting the dock columns.
  private var vHairline: some View {
    Rectangle()
      .fill(BrandColors.separator)
      .frame(width: 1)
  }

  private var topBar: some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: "scope")
        .foregroundStyle(BrandColors.accent)
      Text("fcode")
        .font(BrandTypography.headline)
        .foregroundStyle(BrandColors.textPrimary)
      if let project = workspace.project {
        Text("· \(project.name)")
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textSecondary)
      }

      Spacer()

      Button {
        workspace.isQuickOpenPresented = true
      } label: {
        Label("Open file", systemImage: "magnifyingglass")
      }
      .buttonStyle(.brandSecondary)

      if workspace.taskList != nil {
        Button {
          workspace.importTaskList()
        } label: {
          Image(systemName: "checklist")
        }
        .buttonStyle(.brandIcon)
        .help("Import a different task list (.md)")
      }

      Button {
        workspace.chooseProject()
      } label: {
        Image(systemName: "folder")
      }
      .buttonStyle(.brandIcon)
      .help("Open a different project")

      providerBadge

      Button {
        workspace.isSettingsPresented = true
      } label: {
        Image(systemName: "gearshape")
      }
      .buttonStyle(.brandIcon)
      .help("Settings")
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.vertical, BrandMetrics.Spacing.sm)
    .background(BrandColors.backgroundSecondary)
  }

  /// An always-on badge showing the active AI provider, so you can tell which
  /// one is in use without opening Settings. The dot is green when a key is
  /// configured for it, amber when it still needs one. Click to open Settings.
  private var providerBadge: some View {
    Button {
      workspace.isSettingsPresented = true
    } label: {
      HStack(spacing: BrandMetrics.Spacing.xs) {
        Circle()
          .fill(workspace.hasAnyKeyConfigured ? BrandColors.success : BrandColors.warning)
          .frame(width: 6, height: 6)
        Text(workspace.selectedProvider.rawValue)
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textSecondary)
      }
      .padding(.horizontal, BrandMetrics.Spacing.sm)
      .padding(.vertical, 4)
      .background(
        Capsule()
          .fill(BrandColors.textPrimary.opacity(0.05))
          .overlay(Capsule().strokeBorder(BrandColors.separator))
      )
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .help(workspace.hasAnyKeyConfigured
      ? "AI provider: \(workspace.selectedProvider.rawValue) — click to change in Settings"
      : "AI provider: \(workspace.selectedProvider.rawValue) — no API key set. Click to add one.")
  }

  // MARK: Editor

  private var editorPane: some View {
    VStack(spacing: 0) {
      fileBar
      hairline
      if workspace.openFileURL != nil {
        FocusEditorView(
          text: $workspace.editorText,
          isEditable: true,
          language: CodeLanguage(fileExtension: workspace.openFileURL?.pathExtension ?? ""),
          bridge: workspace.editorBridge,
          onTriggerAI: { workspace.triggerInlineAI() }
        )
      } else {
        EmptyStateView(
          "Nothing open",
          message: "Press ⌘O to open a file. Then select a comment or pseudo-code and press ⌘↩ to let AI fill it in.",
          systemImage: "doc.text.magnifyingglass"
        ) {
          Button("Open a file") {
            workspace.isQuickOpenPresented = true
          }
          .buttonStyle(.brandPrimary)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(BrandColors.backgroundPrimary)
    .overlay(alignment: .top) {
      if let exercise = workspace.typingExercise {
        TypingHUDView(workspace: workspace, exercise: exercise)
          .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
  }

  private var fileBar: some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      if let url = workspace.openFileURL {
        Image(systemName: "doc.text")
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textSecondary)
        Text(url.lastPathComponent)
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textPrimary)
        if workspace.isDraftFile {
          Text("NEW")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(BrandColors.backgroundPrimary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(BrandColors.accent))
            .help("This file doesn't exist yet — it's created when you save (⌘S)")
        } else if workspace.isDirty {
          Circle()
            .fill(BrandColors.warning)
            .frame(width: 6, height: 6)
            .help("Unsaved changes")
        }
      } else {
        Text("No file open")
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textTertiary)
      }

      Spacer()

      if workspace.aiState == .generating || workspace.isSolvingTask {
        HStack(spacing: BrandMetrics.Spacing.xs) {
          ProgressView().controlSize(.small).scaleEffect(0.7)
          Text(workspace.isSolvingTask ? "Working out the task…" : "AI filling in…")
            .font(BrandTypography.caption)
            .foregroundStyle(BrandColors.accent)
        }
      } else if workspace.openFileURL != nil {
        Button {
          workspace.triggerInlineAI()
        } label: {
          Label("Fill selection (⌘↩)", systemImage: "sparkles")
        }
        .buttonStyle(.brandSecondary)
        .disabled(workspace.typingExercise != nil)
        .help("Replace the selected comment / pseudo-code with AI-generated code. With nothing selected, completes the whole task in this file.")
      }

      if workspace.openFileURL != nil {
        Button("Save") {
          workspace.saveFile()
        }
        .buttonStyle(.brandSecondary)
        .disabled(!workspace.isDirty)
      }
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.vertical, BrandMetrics.Spacing.sm)
    .background(BrandColors.backgroundSecondary)
  }

  // MARK: Welcome (no project)

  private var welcome: some View {
    EmptyStateView(
      "Focus on one project",
      message: "fcode zooms into a single project, pins your current task, and lets AI fill in the small pieces. Open a folder to begin.",
      systemImage: "scope"
    ) {
      HStack(spacing: BrandMetrics.Spacing.md) {
        if ProjectStore.defaultProjectURL != nil {
          Button("Import gunk") {
            workspace.importDefaultProject()
          }
          .buttonStyle(.brandPrimary)
        }
        Button("Open a project…") {
          workspace.chooseProject()
        }
        .buttonStyle(ProjectStore.defaultProjectURL != nil ? .brandSecondary : .brandPrimary)
      }
    }
  }

  // MARK: Quick Open overlay

  private var quickOpenOverlay: some View {
    ZStack(alignment: .top) {
      BrandColors.scrim.opacity(0.4)
        .ignoresSafeArea()
        .onTapGesture { workspace.isQuickOpenPresented = false }
      QuickOpenView(workspace: workspace) {
        workspace.isQuickOpenPresented = false
      }
      .padding(.top, 80)
    }
    .transition(.opacity)
  }

  // MARK: Banner

  private func bannerView(_ banner: WorkspaceModel.Banner) -> some View {
    VStack {
      Spacer()
      HStack(spacing: BrandMetrics.Spacing.sm) {
        Image(systemName: icon(for: banner.kind))
          .foregroundStyle(color(for: banner.kind))
        Text(banner.message)
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textPrimary)
        Button {
          workspace.banner = nil
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.brandIcon)
      }
      .padding(.horizontal, BrandMetrics.Spacing.md)
      .padding(.vertical, BrandMetrics.Spacing.sm)
      .fixedSize()
      .brandGlass(cornerRadius: BrandMetrics.Radius.large)
      .padding(.bottom, 90)
    }
    .transition(.move(edge: .bottom).combined(with: .opacity))
    .task(id: banner.message) {
      try? await Task.sleep(for: .seconds(5))
      if workspace.banner == banner {
        workspace.banner = nil
      }
    }
  }

  private func icon(for kind: WorkspaceModel.Banner.Kind) -> String {
    switch kind {
    case .info: return "info.circle"
    case .error: return "exclamationmark.triangle"
    case .success: return "checkmark.circle"
    }
  }

  private func color(for kind: WorkspaceModel.Banner.Kind) -> Color {
    switch kind {
    case .info: return BrandColors.textSecondary
    case .error: return BrandColors.danger
    case .success: return BrandColors.accent
    }
  }
}
