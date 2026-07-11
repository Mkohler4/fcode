import SwiftUI

/// fcode's replacement for a file tree. When you know the name, type to
/// fuzzy-filter. When you don't, browse: the current task's files, the open
/// file, recents, and the whole project grouped by folder (drill in/out) — all
/// in one keyboard-first overlay, never a permanent sidebar.
struct QuickOpenView: View {
  @ObservedObject var workspace: WorkspaceModel
  let onClose: () -> Void

  @State private var query = ""
  @State private var selectedIndex = 0
  /// The folder currently being browsed in the "All" section ("" = project root).
  @State private var currentFolder = ""
  @FocusState private var fieldFocused: Bool

  // MARK: Row model

  /// A small badge on a file row, hinting at its relationship to you.
  private enum Badge {
    case new, open
  }

  /// A flat, renderable row. Headers are non-selectable; arrow keys skip them.
  private enum Row {
    case header(String)
    case file(QuickOpenFile, Badge?)
    case taskFile(TaskFile, exists: Bool, isGlob: Bool)
    case folder(name: String, path: String, count: Int)
    case back(label: String)

    var isSelectable: Bool {
      if case .header = self { return false }
      return true
    }
  }

  private var isSearching: Bool {
    !query.trimmingCharacters(in: .whitespaces).isEmpty
  }

  var body: some View {
    let rows = buildRows()
    return VStack(spacing: 0) {
      searchField
      Divider().overlay(BrandColors.separator)
      if isSearching {
        searchHint(count: rows.filter(\.isSelectable).count)
      } else if !currentFolder.isEmpty {
        breadcrumb
      }
      list(rows)
    }
    .frame(width: 580)
    .brandGlass(cornerRadius: BrandMetrics.Radius.large)
    .onAppear {
      fieldFocused = true
      selectedIndex = firstSelectable(in: buildRows())
    }
    .onExitCommand(perform: onClose)
    .background(keyHandling(rows))
  }

  // MARK: Search field

  private var searchField: some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(BrandColors.textSecondary)
      TextField("Open file — or just browse below…", text: $query)
        .textFieldStyle(.plain)
        .font(BrandTypography.body)
        .focused($fieldFocused)
        .onSubmit { activateSelected(in: buildRows()) }
        .onChange(of: query) {
          selectedIndex = firstSelectable(in: buildRows())
        }
    }
    .padding(BrandMetrics.Spacing.md)
  }

  private func searchHint(count: Int) -> some View {
    sectionBar("\(count) RESULT\(count == 1 ? "" : "S")")
  }

  private var breadcrumb: some View {
    HStack(spacing: BrandMetrics.Spacing.xs) {
      Image(systemName: "folder")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
      Text(currentFolder)
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textSecondary)
        .lineLimit(1)
        .truncationMode(.head)
      Spacer()
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.top, BrandMetrics.Spacing.sm)
  }

  // MARK: List

  private func list(_ rows: [Row]) -> some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
            rowView(row, isSelected: index == selectedIndex)
              .id(index)
              .contentShape(Rectangle())
              .onTapGesture { activate(row) }
          }
        }
      }
      .frame(maxHeight: 360)
      .onChange(of: selectedIndex) {
        proxy.scrollTo(selectedIndex, anchor: .center)
      }
    }
  }

  @ViewBuilder
  private func rowView(_ row: Row, isSelected: Bool) -> some View {
    switch row {
    case .header(let title):
      sectionBar(title)
    case .file(let file, let badge):
      fileRow(
        icon: FileIcon.symbol(forPath: file.relativePath),
        name: file.name,
        path: file.relativePath,
        badge: badge,
        isSelected: isSelected
      )
    case .taskFile(let file, let exists, let isGlob):
      fileRow(
        icon: isGlob ? "asterisk" : (exists ? FileIcon.symbol(forPath: file.path) : "plus.circle"),
        name: (file.path as NSString).lastPathComponent,
        path: file.path,
        badge: exists ? nil : .new,
        isSelected: isSelected
      )
    case .folder(let name, _, let count):
      folderRow(name: name, count: count, isSelected: isSelected)
    case .back(let label):
      backRow(label: label, isSelected: isSelected)
    }
  }

  private func fileRow(
    icon: String,
    name: String,
    path: String,
    badge: Badge?,
    isSelected: Bool
  ) -> some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: icon)
        .font(BrandTypography.caption)
        .foregroundStyle(isSelected ? BrandColors.accent : BrandColors.textTertiary)
        .frame(width: 16)
      Text(name.isEmpty ? path : name)
        .font(BrandTypography.body)
        .foregroundStyle(BrandColors.textPrimary)
      Text(path)
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
        .lineLimit(1)
        .truncationMode(.head)
      Spacer(minLength: 0)
      if let badge {
        badgeView(badge)
      }
    }
    .rowChrome(isSelected: isSelected)
  }

  private func folderRow(name: String, count: Int, isSelected: Bool) -> some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: "folder.fill")
        .font(BrandTypography.caption)
        .foregroundStyle(isSelected ? BrandColors.accent : BrandColors.textSecondary)
        .frame(width: 16)
      Text(name)
        .font(BrandTypography.body)
        .foregroundStyle(BrandColors.textPrimary)
      Spacer(minLength: 0)
      Text("\(count)")
        .font(BrandTypography.caption)
        .monospacedDigit()
        .foregroundStyle(BrandColors.textTertiary)
      Image(systemName: "chevron.right")
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(BrandColors.textTertiary)
    }
    .rowChrome(isSelected: isSelected)
  }

  private func backRow(label: String, isSelected: Bool) -> some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: "chevron.left")
        .font(BrandTypography.caption)
        .foregroundStyle(isSelected ? BrandColors.accent : BrandColors.textSecondary)
        .frame(width: 16)
      Text(label)
        .font(BrandTypography.body)
        .foregroundStyle(BrandColors.textSecondary)
      Spacer(minLength: 0)
    }
    .rowChrome(isSelected: isSelected)
  }

  private func badgeView(_ badge: Badge) -> some View {
    let (text, color): (String, Color)
    switch badge {
    case .new: (text, color) = ("NEW", BrandColors.warning)
    case .open: (text, color) = ("OPEN", BrandColors.accent)
    }
    return Text(text)
      .font(.system(size: 9, weight: .bold))
      .tracking(0.5)
      .foregroundStyle(color)
      .padding(.horizontal, 5)
      .padding(.vertical, 2)
      .background(Capsule().fill(color.opacity(BrandMetrics.Control.tintedFillOpacity)))
  }

  private func sectionBar(_ title: String) -> some View {
    HStack {
      Text(title)
        .font(.system(size: 10, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(BrandColors.textTertiary)
      Spacer()
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.top, BrandMetrics.Spacing.sm)
    .padding(.bottom, 2)
  }

  // MARK: Row building

  private func buildRows() -> [Row] {
    if isSearching {
      let results = QuickOpen.filter(query, in: workspace.fileIndex, limit: 80)
      var rows: [Row] = []
      rows.append(contentsOf: results.map { Row.file($0, nil) })
      return rows
    }

    var rows: [Row] = []

    // Disambiguation: a task ref that matched several files.
    if !workspace.pendingFileMatches.isEmpty {
      rows.append(.header("MATCHES"))
      rows.append(contentsOf: workspace.pendingFileMatches.map { Row.file($0, nil) })
    }

    // This task — the files the current task points you at.
    let taskFiles = currentTaskFiles()
    if !taskFiles.isEmpty {
      rows.append(.header("THIS TASK"))
      rows.append(contentsOf: taskFiles.map { file in
        Row.taskFile(
          file,
          exists: workspace.taskFileExists(file.path),
          isGlob: workspace.isGlobPath(file.path)
        )
      })
    }

    // Open — what you're looking at now.
    if let open = openFileRow() {
      rows.append(.header("OPEN"))
      rows.append(.file(open, .open))
    }

    // Recent — quick re-navigation.
    if !workspace.recentFiles.isEmpty {
      rows.append(.header("RECENT"))
      rows.append(contentsOf: workspace.recentFiles.prefix(6).map { Row.file($0, nil) })
    }

    // All — browse by folder, drill in/out.
    rows.append(.header(currentFolder.isEmpty ? "ALL FILES" : "ALL · \(currentFolder)"))
    if !currentFolder.isEmpty {
      rows.append(.back(label: "Back to \(parentLabel(currentFolder))"))
    }
    let browse = browseChildren(folder: currentFolder)
    rows.append(contentsOf: browse.folders.map {
      Row.folder(name: $0.name, path: $0.path, count: $0.count)
    })
    rows.append(contentsOf: browse.files.map { Row.file($0, nil) })

    return rows
  }

  /// The current task's files (next step's files first, then task-level), unique.
  private func currentTaskFiles() -> [TaskFile] {
    guard let task = workspace.currentTask else { return [] }
    var seen = Set<String>()
    var out: [TaskFile] = []
    for file in (task.nextStep?.files ?? []) + task.files where seen.insert(file.path).inserted {
      out.append(file)
    }
    return out
  }

  /// The currently open file as a `QuickOpenFile` (matched in the index if known).
  private func openFileRow() -> QuickOpenFile? {
    guard let url = workspace.openFileURL else { return nil }
    if let indexed = workspace.fileIndex.first(where: { $0.url == url }) {
      return indexed
    }
    return QuickOpenFile(url: url, relativePath: url.lastPathComponent)
  }

  /// Immediate child folders (with descendant counts) and files of `folder`.
  private func browseChildren(
    folder: String
  ) -> (folders: [(name: String, path: String, count: Int)], files: [QuickOpenFile]) {
    let prefix = folder.isEmpty ? "" : folder + "/"
    var folderCounts: [String: Int] = [:]
    var files: [QuickOpenFile] = []
    for file in workspace.fileIndex {
      guard prefix.isEmpty || file.relativePath.hasPrefix(prefix) else { continue }
      let rest = String(file.relativePath.dropFirst(prefix.count))
      if let slash = rest.firstIndex(of: "/") {
        folderCounts[String(rest[..<slash]), default: 0] += 1
      } else {
        files.append(file)
      }
    }
    let folders = folderCounts
      .map { (name: $0.key, path: prefix + $0.key, count: $0.value) }
      .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    return (folders, files.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
  }

  private func parentLabel(_ folder: String) -> String {
    let parent = parentFolder(folder)
    return parent.isEmpty ? "All files" : (parent as NSString).lastPathComponent
  }

  private func parentFolder(_ folder: String) -> String {
    guard let slash = folder.lastIndex(of: "/") else { return "" }
    return String(folder[..<slash])
  }

  // MARK: Keyboard

  private func keyHandling(_ rows: [Row]) -> some View {
    VStack {
      Button("") { move(-1, in: rows) }
        .keyboardShortcut(.upArrow, modifiers: [])
      Button("") { move(1, in: rows) }
        .keyboardShortcut(.downArrow, modifiers: [])
      Button("") { drillIn(rows) }
        .keyboardShortcut(.rightArrow, modifiers: [])
      Button("") { drillOut() }
        .keyboardShortcut(.leftArrow, modifiers: [])
    }
    .opacity(0)
    .frame(width: 0, height: 0)
  }

  private func move(_ delta: Int, in rows: [Row]) {
    guard !rows.isEmpty else { return }
    var index = selectedIndex
    repeat {
      index += delta
      if index < 0 || index >= rows.count { return }
    } while !rows[index].isSelectable
    selectedIndex = index
  }

  /// Right arrow drills into the selected folder (only meaningful when browsing).
  private func drillIn(_ rows: [Row]) {
    guard rows.indices.contains(selectedIndex),
          case .folder(_, let path, _) = rows[selectedIndex] else { return }
    enterFolder(path)
  }

  /// Left arrow goes up a folder while browsing.
  private func drillOut() {
    guard !isSearching, !currentFolder.isEmpty else { return }
    enterFolder(parentFolder(currentFolder))
  }

  private func enterFolder(_ path: String) {
    currentFolder = path
    selectedIndex = firstSelectable(in: buildRows())
  }

  private func firstSelectable(in rows: [Row]) -> Int {
    rows.firstIndex(where: \.isSelectable) ?? 0
  }

  private func activateSelected(in rows: [Row]) {
    guard rows.indices.contains(selectedIndex) else { return }
    activate(rows[selectedIndex])
  }

  private func activate(_ row: Row) {
    switch row {
    case .header:
      break
    case .file(let file, _):
      workspace.openFile(file)
      onClose()
    case .taskFile(let file, _, _):
      workspace.openProjectFile(relativePath: file.path)
      // openProjectFile may open the editor or re-route to a matches list;
      // close only when it actually opened something (no pending matches).
      if workspace.pendingFileMatches.isEmpty {
        onClose()
      }
    case .folder(_, let path, _):
      enterFolder(path)
    case .back:
      enterFolder(parentFolder(currentFolder))
    }
  }
}

private extension View {
  /// Shared padding + selection background for a picker row.
  func rowChrome(isSelected: Bool) -> some View {
    self
      .padding(.horizontal, BrandMetrics.Spacing.md)
      .padding(.vertical, BrandMetrics.Spacing.sm)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        isSelected
          ? BrandColors.accent.opacity(BrandMetrics.Control.tintedFillOpacity)
          : .clear
      )
  }
}
