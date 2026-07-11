import SwiftUI

/// A deliberately tiny settings sheet: pick the AI provider, its model, and
/// drop in a key. Keys live in the gunk-shared Keychain, so a provider already
/// set up in gunk needs nothing here.
struct SettingsView: View {
  @ObservedObject var workspace: WorkspaceModel
  let onClose: () -> Void

  @State private var provider: LLMProvider = LLMSettings.selectedProvider()
  @State private var model: String = ""
  @State private var taskModel: String = ""
  @State private var apiKey: String = ""
  /// When true, the model is typed by hand rather than picked from presets.
  @State private var isCustomModel = false

  private static let customTag = "__custom__"

  var body: some View {
    VStack(alignment: .leading, spacing: BrandMetrics.Spacing.lg) {
      HStack {
        SectionHeader("Inline AI", systemImage: "sparkles")
        Spacer()
        Button {
          onClose()
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.brandIcon)
      }

      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
        Text("Provider")
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textSecondary)
        Picker("Provider", selection: $provider) {
          ForEach(LLMProvider.allCases) { provider in
            Text(provider.rawValue).tag(provider)
          }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .onChange(of: provider) {
          workspace.setSelectedProvider(provider)
          loadForProvider()
        }
      }

      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
        Text("Model")
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textSecondary)

        Picker("Model", selection: modelSelection) {
          ForEach(provider.presetModels, id: \.self) { preset in
            Text(preset).tag(preset)
          }
          Divider()
          Text("Custom…").tag(Self.customTag)
        }
        .labelsHidden()
        .pickerStyle(.menu)

        if isCustomModel {
          TextField(provider.defaultModel, text: $model)
            .textFieldStyle(.roundedBorder)
            .font(BrandTypography.mono)
            .onChange(of: model) {
              LLMSettings.setModel(model, for: provider)
            }
        }
      }

      VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
        Text("Task update model")
          .font(BrandTypography.callout)
          .foregroundStyle(BrandColors.textSecondary)
        TextField(provider.largeDefaultModel, text: $taskModel)
          .textFieldStyle(.roundedBorder)
          .font(BrandTypography.mono)
          .onChange(of: taskModel) {
            LLMSettings.setTaskUpdateModel(taskModel, for: provider)
          }
        Text("Used only when updating a task with AI — a larger, separate model from the everyday one above.")
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textTertiary)
      }

      if provider == .ollama {
        Text("Ollama runs locally — no key needed. Make sure it's running at \(OllamaClient.defaultBaseURL.absoluteString).")
          .font(BrandTypography.caption)
          .foregroundStyle(BrandColors.textTertiary)
      } else {
        VStack(alignment: .leading, spacing: BrandMetrics.Spacing.sm) {
          Text("API key")
            .font(BrandTypography.callout)
            .foregroundStyle(BrandColors.textSecondary)
          SecureField("\(provider.rawValue) API key", text: $apiKey)
            .textFieldStyle(.roundedBorder)
          HStack(spacing: BrandMetrics.Spacing.sm) {
            Button("Save key") {
              workspace.saveAPIKey(apiKey, for: provider)
            }
            .buttonStyle(.brandPrimary)
            .disabled(apiKey.isEmpty)

            if workspace.currentAPIKey(for: provider).isEmpty == false {
              Label("Key stored", systemImage: "checkmark.circle.fill")
                .font(BrandTypography.caption)
                .foregroundStyle(BrandColors.success)
            }
          }
          Text("Stored locally in `.fcode-secrets.json` (gitignored) — no Keychain access.")
            .font(BrandTypography.caption)
            .foregroundStyle(BrandColors.textTertiary)
        }
      }

      Spacer()
    }
    .padding(BrandMetrics.Spacing.xl)
    .frame(width: 420, height: 560)
    .background(BrandColors.backgroundPrimary)
    .onAppear(perform: loadForProvider)
  }

  /// Drives the model menu: a preset tag, or the "custom" sentinel.
  private var modelSelection: Binding<String> {
    Binding(
      get: { isCustomModel ? Self.customTag : model },
      set: { selected in
        if selected == Self.customTag {
          isCustomModel = true
        } else {
          isCustomModel = false
          model = selected
          LLMSettings.setModel(selected, for: provider)
        }
      }
    )
  }

  private func loadForProvider() {
    model = LLMSettings.model(for: provider)
    taskModel = LLMSettings.taskUpdateModel(for: provider)
    isCustomModel = !provider.presetModels.contains(model)
    let stored = workspace.currentAPIKey(for: provider)
    // Show a masked placeholder rather than the raw secret.
    apiKey = stored.isEmpty ? "" : ""
  }
}
