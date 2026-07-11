import SwiftUI

/// Keyboard-first menu commands for the focused loop. The shortcuts are the
/// real interface — open a file, fill a selection, run/hide the terminal —
/// so the window can stay chrome-light.
struct FcodeCommands: Commands {
  @ObservedObject var workspace: WorkspaceModel

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button("Open Project…") {
        workspace.chooseProject()
      }
      .keyboardShortcut("o", modifiers: [.command, .shift])

      Button("Open File…") {
        workspace.isQuickOpenPresented = true
      }
      .keyboardShortcut("o", modifiers: [.command])
      .disabled(workspace.project == nil)

      Button("Import Tasks…") {
        workspace.importTaskList()
      }
      .disabled(workspace.project == nil)

      Button("Create Starter Task List") {
        workspace.createStarterTaskList()
      }
      .disabled(workspace.project == nil)

      Button("Task-List Format…") {
        workspace.isTaskFormatHelpPresented = true
      }
    }

    CommandGroup(replacing: .saveItem) {
      Button("Save") {
        workspace.saveFile()
      }
      .keyboardShortcut("s", modifiers: [.command])
      .disabled(!workspace.isDirty)
    }

    CommandMenu("Focus") {
      Button("Fill Selection with AI") {
        workspace.triggerInlineAI()
      }
      .keyboardShortcut(.return, modifiers: [.command])
      .disabled(workspace.project == nil)

      Button("Expand Task with AI") {
        workspace.expandCurrentTask()
      }
      .keyboardShortcut("e", modifiers: [.command, .shift])
      .disabled(workspace.currentTask == nil)

      Button("Type Out Task") {
        workspace.startTypingTask()
      }
      .keyboardShortcut("t", modifiers: [.command, .control])
      .disabled(workspace.currentTask == nil)

      Button("Update Task with AI…") {
        workspace.isTaskUpdateBarPresented = true
      }
      .keyboardShortcut("u", modifiers: [.command, .option])
      .disabled(workspace.currentTask == nil)

      Button("Complete Current Task") {
        workspace.completeCurrentTask()
      }
      .keyboardShortcut(.return, modifiers: [.command, .shift])
      .disabled(workspace.currentTask == nil)

      Divider()

      Button("Typing Stats…") {
        workspace.isTypingStatsPresented = true
      }

      Divider()

      Button(workspace.isTerminalExpanded ? "Hide Terminal" : "Show Terminal") {
        workspace.toggleTerminal()
      }
      .keyboardShortcut("j", modifiers: [.command])
      .disabled(workspace.project == nil)

      Button("Settings…") {
        workspace.isSettingsPresented = true
      }
      .keyboardShortcut(",", modifiers: [.command])
    }
  }
}
