import SwiftUI

@main
struct FcodeApp: App {
  @StateObject private var workspace = WorkspaceModel()

  var body: some Scene {
    Window("fcode", id: "main") {
      FocusShellView(workspace: workspace)
        .frame(minWidth: 900, minHeight: 600)
        .preferredColorScheme(.dark)
    }
    .windowStyle(.hiddenTitleBar)
    .commands {
      FcodeCommands(workspace: workspace)
    }
  }
}
