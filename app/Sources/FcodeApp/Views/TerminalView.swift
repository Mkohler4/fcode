import SwiftUI

/// The collapsible integrated terminal docked at the bottom of the shell.
/// Collapsed it's a single bar; expanded it shows the command history and an
/// input field scoped to the project directory.
struct TerminalView: View {
  @ObservedObject var workspace: WorkspaceModel
  @ObservedObject var terminal: TerminalRunner
  /// When docked beside the task, the output grows to fill the dock height
  /// instead of a fixed 220pt block.
  var fillsHeight: Bool = false
  @State private var commandInput = ""
  @FocusState private var inputFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      header
      if workspace.isTerminalExpanded || fillsHeight {
        Divider().overlay(BrandColors.separator)
        outputArea
        inputBar
      }
    }
    .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
    .background(BrandColors.backgroundSecondary)
    .animation(BrandMotion.standard, value: workspace.isTerminalExpanded)
  }

  private var header: some View {
    Button {
      workspace.toggleTerminal()
    } label: {
      HStack(spacing: BrandMetrics.Spacing.sm) {
        Image(systemName: "terminal")
          .foregroundStyle(BrandColors.accent)
        Text("Terminal")
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textPrimary)
        if terminal.isRunning {
          ProgressView()
            .controlSize(.small)
            .scaleEffect(0.7)
        }
        Spacer()
        if !fillsHeight {
          Image(systemName: workspace.isTerminalExpanded ? "chevron.down" : "chevron.up")
            .font(BrandTypography.caption)
            .foregroundStyle(BrandColors.textSecondary)
        }
      }
      .padding(.horizontal, BrandMetrics.Spacing.md)
      .padding(.vertical, BrandMetrics.Spacing.sm)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(fillsHeight)
  }

  private var outputArea: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: BrandMetrics.Spacing.md) {
          if terminal.history.isEmpty {
            Text("Run build, test, or git commands here — they run inside your project folder.")
              .font(BrandTypography.caption)
              .foregroundStyle(BrandColors.textTertiary)
              .padding(.top, BrandMetrics.Spacing.xs)
          }
          ForEach(terminal.history) { entry in
            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: BrandMetrics.Spacing.xs) {
                Text("❯")
                  .foregroundStyle(BrandColors.accent)
                Text(entry.command)
                  .foregroundStyle(BrandColors.textPrimary)
                if let code = entry.exitCode, code != 0 {
                  Text("exit \(code)")
                    .foregroundStyle(BrandColors.danger)
                }
              }
              .font(BrandTypography.mono)

              if !entry.output.isEmpty {
                Text(entry.output)
                  .font(BrandTypography.mono)
                  .foregroundStyle(BrandColors.textSecondary)
                  .textSelection(.enabled)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
            .id(entry.id)
          }
          Color.clear.frame(height: 1).id("bottom")
        }
        .padding(.horizontal, BrandMetrics.Spacing.md)
        .padding(.vertical, BrandMetrics.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(maxHeight: fillsHeight ? .infinity : 220)
      .onChange(of: terminal.history) {
        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
      }
    }
  }

  private var inputBar: some View {
    HStack(spacing: BrandMetrics.Spacing.sm) {
      Text("❯")
        .font(BrandTypography.mono)
        .foregroundStyle(BrandColors.accent)
      TextField("command", text: $commandInput)
        .textFieldStyle(.plain)
        .font(BrandTypography.mono)
        .foregroundStyle(BrandColors.textPrimary)
        .focused($inputFocused)
        .onSubmit(runCommand)

      if terminal.isRunning {
        Button("Stop") { terminal.cancel() }
          .buttonStyle(.brandDestructive)
      } else {
        Button("Run", action: runCommand)
          .buttonStyle(.brandSecondary)
          .disabled(commandInput.trimmingCharacters(in: .whitespaces).isEmpty)
      }

      Button {
        terminal.clear()
      } label: {
        Image(systemName: "trash")
      }
      .buttonStyle(.brandIcon)
      .help("Clear terminal history")
      .disabled(terminal.isRunning || terminal.history.isEmpty)
    }
    .padding(.horizontal, BrandMetrics.Spacing.md)
    .padding(.vertical, BrandMetrics.Spacing.sm)
  }

  private func runCommand() {
    let command = commandInput
    terminal.run(command)
    commandInput = ""
    inputFocused = true
  }
}
