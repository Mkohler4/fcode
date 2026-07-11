import SwiftUI

/// The left panel: a tab switch between the current TASK and a browsable FILES
/// tree. fcode still keeps you focused (Quick Open with ⌘O is the fast path),
/// but a persistent file selector is here when you want to see and click through
/// the whole project. The panel can be closed to give the code the full width.
struct SidebarView: View {
  @ObservedObject var workspace: WorkspaceModel
  @State private var tab: SidebarTab = .task

  enum SidebarTab: String, CaseIterable { case task = "Task", files = "Files" }

  var body: some View {
    VStack(spacing: 0) {
      header
      Rectangle().fill(BrandColors.separator).frame(height: 1)
      switch tab {
      case .task:
        TaskHeaderView(workspace: workspace, layout: .panel)
      case .files:
        FileTreeView(workspace: workspace)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(BrandColors.backgroundSecondary)
  }

  private var header: some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Button {
        workspace.toggleTaskPanel()
      } label: {
        Image(systemName: "chevron.left")
      }
      .buttonStyle(.brandIcon)
      .help("Close the panel")

      Picker("", selection: $tab) {
        ForEach(SidebarTab.allCases, id: \.self) { option in
          Text(option.rawValue).tag(option)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()

      Spacer(minLength: 0)
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.vertical, BrandMetrics.Spacing.sm)
    .background(BrandColors.backgroundSecondary)
  }
}

/// A browsable, always-live file tree of the project's text files. It's built
/// from the same index Quick Open uses, so it updates in real time as files are
/// created or removed (the workspace reindexes on FSEvents + after commands).
/// Click a file to open it; the open file is highlighted.
struct FileTreeView: View {
  @ObservedObject var workspace: WorkspaceModel

  var body: some View {
    Group {
      if workspace.fileIndex.isEmpty {
        empty
      } else {
        tree
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(BrandColors.backgroundSecondary)
  }

  private var tree: some View {
    let nodes = FileTreeBuilder.build(from: workspace.fileIndex)
    return List {
      OutlineGroup(nodes, children: \.optionalChildren) { node in
        row(node)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 1, leading: 2, bottom: 1, trailing: 2))
      }
    }
    .listStyle(.sidebar)
    .scrollContentBackground(.hidden)
    .environment(\.defaultMinListRowHeight, 26)
  }

  @ViewBuilder
  private func row(_ node: FileTreeNode) -> some View {
    if node.isDirectory {
      Label(node.name, systemImage: "folder.fill")
        .font(BrandTypography.callout)
        .foregroundStyle(BrandColors.textSecondary)
        .lineLimit(1)
    } else {
      let isCurrent = node.url != nil && node.url == workspace.openFileURL
      Button {
        workspace.openProjectFile(relativePath: node.id)
      } label: {
        Label {
          Text(node.name)
            .lineLimit(1)
            .foregroundStyle(isCurrent ? BrandColors.accent : BrandColors.textPrimary)
        } icon: {
          Image(systemName: FileIcon.symbol(forPath: node.name))
            .foregroundStyle(isCurrent ? BrandColors.accent : BrandColors.textTertiary)
        }
        .font(BrandTypography.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("Open \(node.id)")
    }
  }

  private var empty: some View {
    VStack(spacing: BrandMetrics.Spacing.sm) {
      Image(systemName: "folder")
        .font(.system(size: 22))
        .foregroundStyle(BrandColors.textTertiary)
      Text("No files yet")
        .font(BrandTypography.callout)
        .foregroundStyle(BrandColors.textSecondary)
      Text("Files appear here as soon as they're created.")
        .font(BrandTypography.caption)
        .foregroundStyle(BrandColors.textTertiary)
        .multilineTextAlignment(.center)
    }
    .padding(BrandMetrics.Spacing.lg)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// One node in the file tree: a folder (with children) or a file (with a URL).
/// `id` is the relative path, so it's stable across reindexes — OutlineGroup
/// keeps folders expanded when the tree refreshes underneath it.
struct FileTreeNode: Identifiable, Hashable {
  let id: String
  let name: String
  let url: URL?
  let isDirectory: Bool
  let children: [FileTreeNode]

  /// `nil` for files so OutlineGroup renders them as leaves (no disclosure).
  var optionalChildren: [FileTreeNode]? { isDirectory ? children : nil }
}

/// Turns the flat list of relative paths from the index into a nested tree,
/// folders before files, alphabetized within each level.
enum FileTreeBuilder {
  private final class Node {
    let name: String
    let path: String
    var url: URL?
    var isDirectory: Bool
    var children: [String: Node] = [:]

    init(name: String, path: String, url: URL?, isDirectory: Bool) {
      self.name = name
      self.path = path
      self.url = url
      self.isDirectory = isDirectory
    }
  }

  static func build(from files: [QuickOpenFile]) -> [FileTreeNode] {
    let root = Node(name: "", path: "", url: nil, isDirectory: true)

    for file in files {
      let parts = file.relativePath.split(separator: "/").map(String.init)
      guard !parts.isEmpty else { continue }
      var current = root
      var accumulated = ""

      for (index, part) in parts.enumerated() {
        accumulated = accumulated.isEmpty ? part : accumulated + "/" + part
        let isLeaf = index == parts.count - 1
        if let existing = current.children[part] {
          current = existing
        } else {
          let node = Node(
            name: part,
            path: accumulated,
            url: isLeaf ? file.url : nil,
            isDirectory: !isLeaf
          )
          current.children[part] = node
          current = node
        }
      }
    }

    return convert(root)
  }

  private static func convert(_ node: Node) -> [FileTreeNode] {
    node.children.values
      .map { child in
        FileTreeNode(
          id: child.path,
          name: child.name,
          url: child.url,
          isDirectory: child.isDirectory,
          children: convert(child)
        )
      }
      .sorted { first, second in
        if first.isDirectory != second.isDirectory {
          return first.isDirectory
        }
        return first.name.localizedStandardCompare(second.name) == .orderedAscending
      }
  }
}
