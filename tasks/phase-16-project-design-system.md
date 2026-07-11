# Phase 16 — Project design system (make designs first-class)

Today fcode can import a task list and build code, but a *design* is not a
first-class thing. When you hand fcode an HTML mockup it can't treat it as a
reference, extract a design system from it, preview it next to the work, or turn
it into a grounded build plan — all of that has to be done by hand (which is
exactly how the "Design tokens" section of the personal-website `TASKS.md` got
written). This phase makes a **project design** first-class: attach an HTML/image
reference to the open project, derive an editable **design system** of tokens
(colors, fonts, spacing, radii, shadows) persisted as a small JSON, **preview**
the reference and token swatches inside fcode, and **generate a grounded
`TASKS.md`** from the design + tokens — the "make this" workflow, automated.

Design notes, grounded in the current code:

- Name it distinctly from fcode's OWN brand. fcode's app styling lives in
  `Design/` (`BrandColors`, `BrandTypography`, `BrandMetrics`, `Design/Components/*`)
  and must NOT be touched. The new, project-facing feature lives under a new
  path `app/Sources/FcodeApp/DesignSystem/` with types named `ProjectDesign*` /
  `DesignSystem` so the two never collide.
- Models first, pure and `Codable`: `DesignSystem/DesignReference.swift` (what
  reference is attached — HTML and/or image, by relative path + kind) and
  `DesignSystem/DesignSystem.swift` (the token model — colors/fonts/spacing/
  radii/shadows — `Codable` so it round-trips a small on-disk JSON the developer
  can view and edit).
- Persist per-project like the task file does. `DesignSystem/DesignSystemStore.swift`
  mirrors `Project/ProjectStore.swift` + the per-project `taskFileKey(for:)`
  pattern in `WorkspaceModel.swift`: reference files are copied into `.fcode/design/`
  inside the project (so they're committable and watchable), the tokens live in
  `.fcode/design-system.json`, and the attached reference pointer is remembered
  per-project in `UserDefaults`. Nothing existing is clobbered.
- AI services mirror `AI/TaskExpansionService.swift` and `AI/TaskUpdateService.swift`
  exactly: a `Context` struct, `LLMSettings.makeClient`, a strict `jsonSchema`,
  structured-JSON parsing, and a static `parse(_:)` so tests can exercise it
  without a live call. `AI/DesignTokenExtractionService.swift` turns reference
  HTML into a `DesignSystem`; `AI/DesignTasksService.swift` turns the design +
  tokens into a structured multi-task plan. Both never block the main actor.
- Anything that writes a user file is **staged then reviewed** (Accept/Discard),
  exactly like `WorkspaceModel.PendingTaskUpdate` + `Views/TaskUpdateReviewView.swift`:
  a `PendingDesignTokens` for extraction and a `PendingDesignTasks` for
  generation, applied only on Accept.
- Generating a `TASKS.md` reuses the lossless renderer. `DesignSystem/DesignTasksMarkdown.swift`
  composes a full document from `## Phase` headers + `- [ ] Title` lines + the
  existing `TaskMarkdownParser.renderBlock(...)` per task, so the output parses
  back cleanly with `TaskMarkdownParser.parse(...)` and drives fcode immediately.
- Preview uses WebKit. **There is no web view in the repo yet** —
  `Views/WebPreview.swift` wraps `WKWebView` via `NSViewRepresentable` (the first
  WebKit use in fcode). `Views/DesignSwatchView.swift` renders token swatches and
  `Views/DesignPanelView.swift` combines the reference preview + swatches, styled
  ONLY with `Design/Brand*` tokens. It's presented as a sheet from
  `Views/FocusShellView.swift` like the other review sheets, opened from a control
  in `Views/TaskHeaderView.swift` and a `Views/FcodeCommands.swift` shortcut.
- A design reference edited on disk can hot-reload the same way the task list
  does: `Editor/FileWatcher.swift` already watches the project tree and
  `WorkspaceModel.reloadTaskListIfChangedExternally()` is the template.

Work top-down: models/persistence → services → preview UI → generation → iterate
→ tests. The app builds green after EVERY task, and each task edits ONE primary
file so "Type out task" stays clean.

---

## Phase A — Design models & per-project persistence

- [x] A-1 — Add the DesignReference model
  Goal: a small `Codable` value describing the design reference attached to the
  project — its kind (HTML or image) and its path relative to the project root.
  Why: this is the anchor everything else hangs off — extraction reads it,
  preview renders it, generation is grounded in it. Making it a tiny pure
  `Codable` type first (no UI, no AI) means the app still builds green and you
  learn the data shape before wiring any behavior. Keeping the reference as a
  relative path (not an absolute URL) is what lets it live inside the repo and
  be committed/watched like any other project file.
  Files:
    - app/Sources/FcodeApp/DesignSystem/DesignReference.swift — the reference model (new)
  Commands:
    - cd app && swift build
  Steps:
    - [x] create the DesignSystem folder and add an enum `DesignReferenceKind: String, Codable { case html, image }` → app/Sources/FcodeApp/DesignSystem/DesignReference.swift
    - [x] add `struct DesignReference: Codable, Equatable` with `kind: DesignReferenceKind` and `relativePath: String`, plus a `///` doc comment on WHY it's stored relative
    - [x] add a computed `displayName` (the last path component) for the UI to label the chip
    - [x] build it → `cd app && swift build`
  Done when:
    - [ ] `DesignReference` compiles and encodes/decodes to JSON
    - [ ] `cd app && swift build` succeeds

- [x] A-2 — Add the DesignSystem token model
  Goal: a `Codable` `DesignSystem` holding the editable tokens — named colors,
  fonts, spacing, radii, and shadows — that round-trips a small JSON.
  Why: this is the thing that used to be hand-written as the "Design tokens"
  section of the personal-website `TASKS.md`. Modeling it as typed, `Codable`
  data (not free text) is what makes it viewable, editable, previewable, and
  feedable into generation. Naming it `DesignSystem` under the new folder keeps
  it firmly separate from fcode's own `BrandColors`/`BrandMetrics`. Keep the
  fields as simple name/value pairs so a human (or the extractor) can author the
  JSON by hand.
  Prerequisites: A-1.
  Files:
    - app/Sources/FcodeApp/DesignSystem/DesignSystem.swift — the token model (new)
  Commands:
    - cd app && swift build
  Steps:
    - [x] add `struct DesignToken: Codable, Equatable { var name: String; var value: String }` for the generic name/value pair → app/Sources/FcodeApp/DesignSystem/DesignSystem.swift
    - [x] add `struct DesignSystem: Codable, Equatable` with `colors`, `fonts`, `spacing`, `radii`, `shadows` arrays of `DesignToken`
    - [x] add a `static let empty` and an `isEmpty` computed property so callers can detect "nothing extracted yet"
    - [x] document WHY tokens are stored as strings (CSS-ish values the developer edits and the generator quotes verbatim)
    - [x] build it → `cd app && swift build`
  Done when:
    - [ ] a sample `DesignSystem` encodes to and decodes from pretty-printed JSON unchanged
    - [ ] `cd app && swift build` succeeds

- [x] A-3 — Add DesignSystemStore for per-project persistence
  Goal: a store that reads/writes the tokens JSON at `.fcode/design-system.json`,
  copies an attached reference into `.fcode/design/`, and remembers the attached
  reference per-project in `UserDefaults`.
  Why: this teaches fcode's per-project persistence conventions in one place —
  `Project/ProjectStore.swift` for the on-disk + `UserDefaults` split, and the
  `taskFileKey(for:)` idiom in `WorkspaceModel.swift` for namespacing a key by
  project path so opening another repo never drags this one's design along.
  Writing tokens to a real file (not just defaults) is what makes them
  git-committable and editable outside fcode; copying the reference into `.fcode/`
  keeps it inside the watched tree for hot-reload later.
  Prerequisites: A-2.
  Files:
    - app/Sources/FcodeApp/DesignSystem/DesignSystemStore.swift — per-project load/save (new)
  Commands:
    - cd app && swift build
  Steps:
    - [x] add `loadDesignSystem(projectRoot:) -> DesignSystem?` that decodes `.fcode/design-system.json`, returning nil when absent → app/Sources/FcodeApp/DesignSystem/DesignSystemStore.swift
    - [x] add `saveDesignSystem(_:projectRoot:)` that pretty-prints the JSON, creating `.fcode/` if needed (mirror `createAndOpenFile`'s `createDirectory(withIntermediateDirectories:)`)
    - [x] add `attachReference(from:projectRoot:) -> DesignReference` that copies the chosen file into `.fcode/design/` and infers kind from the extension (html vs image)
    - [x] add `reference(projectRoot:)` / `setReference(_:projectRoot:)` persisting the pointer under a per-project `UserDefaults` key (mirror `taskFileKey(for:)`)
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] saving then loading a `DesignSystem` returns an equal value
    - [ ] attaching a file lands a copy under `.fcode/design/` and returns a `DesignReference`
    - [ ] `cd app && swift build` succeeds

- [ ] A-4 — Wire design state into WorkspaceModel
  Goal: give the workspace `@Published` design state (`designReference`,
  `designSystem`) and an `attachDesignReference()` entry point, loading any saved
  design when a project opens.
  Why: `WorkspaceModel` is the single `@MainActor` source of truth, so all
  per-project design state, loading, and service wiring belongs here beside the
  task/editor/terminal state. Loading the design inside `apply(project:)` (next
  to `restoreLastTaskFile()`) means switching projects swaps the design cleanly,
  and using an `NSOpenPanel` mirrors `importTaskList()` so the attach flow feels
  native and familiar.
  Prerequisites: A-3.
  Files:
    - app/Sources/FcodeApp/WorkspaceModel.swift — design state + attach/load
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `@Published private(set) var designReference: DesignReference?` and `@Published private(set) var designSystem: DesignSystem?` plus a `lazy var designStore = DesignSystemStore()` → app/Sources/FcodeApp/WorkspaceModel.swift
    - [ ] add `private func loadProjectDesign()` that reads the store's reference + tokens for the current project, and call it from `apply(project:)`
    - [ ] add `func attachDesignReference()` that runs an `NSOpenPanel` (html/image types) like `importTaskList()`, copies via `designStore.attachReference`, and updates `designReference`
    - [ ] set a success/info `banner` and clear stale design when a project has none (mirror `clearTaskList()`)
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] attaching a reference persists it and republishes `designReference`
    - [ ] reopening the project restores the saved reference + tokens
    - [ ] `cd app && swift build` succeeds

---

## Phase B — Extract a design system with AI

- [ ] B-1 — Create DesignTokenExtractionService
  Goal: a structured-JSON AI service that reads the reference HTML (and a note
  about any screenshot) and returns a `DesignSystem` — colors, fonts, spacing,
  radii, shadows — with a strict schema and a static `parse(_:)`.
  Why: this is the automation of the hand-written "Design tokens" step. Mirroring
  `AI/TaskExpansionService.swift` (a `Context` struct, `LLMSettings.makeClient`,
  a strict `jsonSchema`, and `strings(_:)`-style parsing) keeps the output
  parseable and consistent with the rest of fcode's AI layer, and exposing a
  static `parse(_:)` like `TaskUpdateService.parse` lets you unit-test the JSON
  handling with no live call. Grounding the extraction in the actual reference
  (not the model's imagination) is the whole point — it must only emit tokens the
  HTML/screenshot supports.
  Prerequisites: A-2.
  Files:
    - app/Sources/FcodeApp/AI/DesignTokenExtractionService.swift — the extractor (new)
  Commands:
    - cd app && swift build
  Steps:
    - [ ] define `struct Context { projectName; referenceKind; referenceHTML; imageNote }` mirroring `TaskExpansionService.Context` → app/Sources/FcodeApp/AI/DesignTokenExtractionService.swift
    - [ ] add `func extract(_:) async throws -> DesignSystem` using `LLMSettings.selectedProvider` + `model(for:)` + `makeClient`
    - [ ] add a static `parse(_ json:) throws -> DesignSystem` that maps the JSON arrays into `DesignToken`s (tolerate missing sections), throwing `invalidStructuredOutput` when empty
    - [ ] write a strict `jsonSchema` (object with `colors`/`fonts`/`spacing`/`radii`/`shadows` arrays of `{name,value}`) and a system prompt: extract only tokens the reference supports, no backticks, no markdown
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] a sample structured-output JSON parses into a populated `DesignSystem`
    - [ ] `cd app && swift build` succeeds

- [ ] B-2 — Stage token extraction in WorkspaceModel
  Goal: add `requestDesignTokenExtraction()` that reads the reference file, calls
  the service off the main actor, and stages a `PendingDesignTokens` for review;
  plus `acceptDesignTokens()` / `discardDesignTokens()`.
  Why: extraction writes `.fcode/design-system.json` — a user file — so it must
  be staged-then-reviewed, never auto-written, exactly like `PendingTaskUpdate`
  in `WorkspaceModel`. Reusing that shape (a `@Published` pending struct, an
  `isExtractingTokens` re-entry guard like `isUpdatingTask`, Accept routing to
  `designStore.saveDesignSystem`) teaches fcode's trust model and keeps the human
  in control of their own design system.
  Prerequisites: A-4, B-1.
  Files:
    - app/Sources/FcodeApp/WorkspaceModel.swift — extraction request + staging
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `struct PendingDesignTokens: Identifiable, Equatable` holding `proposed: DesignSystem` and the current tokens for the review diff → app/Sources/FcodeApp/WorkspaceModel.swift
    - [ ] add `@Published var pendingDesignTokens` and `@Published private(set) var isExtractingTokens` (guard re-entry like `isUpdatingTask`)
    - [ ] add `requestDesignTokenExtraction()`: guard `hasAnyKeyConfigured` + a reference, read the reference HTML from disk, build `Context`, call `extract` in a `Task`, stage the result
    - [ ] add `acceptDesignTokens()` (save via `designStore`, set `designSystem`, banner) and `discardDesignTokens()`
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] extraction stages a `PendingDesignTokens` without writing to disk
    - [ ] Accept writes `.fcode/design-system.json` and republishes `designSystem`; Discard leaves it untouched
    - [ ] `cd app && swift build` succeeds

---

## Phase C — Preview the design inside fcode

- [ ] C-1 — Wrap WKWebView as WebPreview
  Goal: an `NSViewRepresentable` that hosts a `WKWebView` and loads a local HTML
  file (with read access to its directory) so the reference renders live.
  Why: there is NO web view in fcode yet — this is the first WebKit use, so it's
  worth isolating in one tiny file. `NSViewRepresentable` is the standard
  SwiftUI↔AppKit bridge (the editor already bridges via `EditorBridge`), and
  `loadFileURL(_:allowingReadAccessTo:)` is what safely renders an on-disk mockup
  without a server. Keeping it a dumb, path-driven wrapper makes the preview
  reusable and easy to reason about.
  Files:
    - app/Sources/FcodeApp/Views/WebPreview.swift — WKWebView wrapper (new)
  Commands:
    - cd app && swift build
  Steps:
    - [ ] `import WebKit` and add `struct WebPreview: NSViewRepresentable` with a `fileURL: URL` property → app/Sources/FcodeApp/Views/WebPreview.swift
    - [ ] `makeNSView` returns a configured `WKWebView`; `updateNSView` calls `loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())`
    - [ ] document WHY it needs directory read access (relative asset/CSS links in the mockup)
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] pointing `WebPreview` at a local `.html` file renders it
    - [ ] `cd app && swift build` succeeds

- [ ] C-2 — Render token swatches with DesignSwatchView
  Goal: a SwiftUI view that shows a `DesignSystem`'s tokens as labeled swatches —
  color chips for colors, sample rows for fonts/spacing/radii/shadows — styled
  only with `Design/Brand*` tokens.
  Why: the target has to be *visible* next to the work, and swatches make an
  abstract JSON tangible. This is pure presentation (no AI, no persistence), so
  it's a clean place to practice fcode's house styling rule: never raw `Color`
  literals or magic numbers — only `BrandColors`, `BrandTypography`, and
  `BrandMetrics` (as `Design/Components/SectionHeader.swift` and the other
  components do). Parsing a color token's string into a `Color` is the one bit of
  real logic and belongs here.
  Prerequisites: A-2.
  Files:
    - app/Sources/FcodeApp/Views/DesignSwatchView.swift — token swatches (new)
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `struct DesignSwatchView: View` taking a `DesignSystem`, laid out with `BrandMetrics.Spacing` → app/Sources/FcodeApp/Views/DesignSwatchView.swift
    - [ ] render color tokens as a chip + name + value, using a small hex/`Color` parser (fall back to a neutral chip when unparseable)
    - [ ] render fonts/spacing/radii/shadows as labeled `BrandTypography.mono` rows grouped under `SectionHeader`s
    - [ ] show an empty state ("No tokens yet — extract them from the reference") when `designSystem.isEmpty`
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] passing a populated `DesignSystem` shows color chips + token rows
    - [ ] the view uses only `Brand*` tokens (no literal colors / numbers)
    - [ ] `cd app && swift build` succeeds

- [ ] C-3 — Combine preview + swatches in DesignPanelView
  Goal: a panel that shows the attached reference (via `WebPreview` for HTML, an
  `Image` for a screenshot) beside the `DesignSwatchView`, with actions to attach
  a reference, extract tokens, and (later) generate tasks.
  Why: this is the surface that puts the design next to the code. Composing the
  two child views (rather than one mega-view) keeps each piece testable and
  mirrors how `FocusShellView` assembles panes. Wiring its buttons to
  `workspace.attachDesignReference()` / `requestDesignTokenExtraction()` connects
  the earlier phases into something usable, and reading the reference URL from the
  store keeps the panel stateless.
  Prerequisites: C-1, C-2, B-2.
  Files:
    - app/Sources/FcodeApp/Views/DesignPanelView.swift — the design surface (new)
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `struct DesignPanelView: View` with an `@ObservedObject var workspace` and an `onClose` closure (mirror `SettingsView`) → app/Sources/FcodeApp/Views/DesignPanelView.swift
    - [ ] resolve the reference to an absolute URL under `.fcode/design/`; show `WebPreview` for `.html`, `Image(nsImage:)` for an image, else an "Attach a reference" empty state
    - [ ] put `DesignSwatchView(workspace.designSystem ?? .empty)` alongside it, with a spinner while `workspace.isExtractingTokens`
    - [ ] add a toolbar row: "Attach reference", "Extract tokens", and a disabled-for-now "Generate tasks" button, styled `.brandSecondary`/`.brandPrimary`
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] with an HTML reference attached, the panel renders it beside the swatches
    - [ ] "Extract tokens" triggers extraction and shows the spinner
    - [ ] `cd app && swift build` succeeds

- [ ] C-4 — Surface the design panel (sheet + review + command)
  Goal: present `DesignPanelView` and the token-extraction review from
  `FocusShellView`, and add a "Design…" control + shortcut to open it.
  Why: a feature nobody can reach isn't done. This mirrors the existing sheet
  plumbing in `FocusShellView` (`.sheet(item: $workspace.pendingTaskUpdate)`) and
  the command pattern in `FcodeCommands` (⌥⌘U for task update), so the design
  panel joins the app the same way every other surface did. Adding a
  `DesignTokensReviewView` for the staged tokens completes the stage-then-review
  loop from B-2 with the same trust model as `TaskUpdateReviewView`.
  Prerequisites: C-3.
  Files:
    - app/Sources/FcodeApp/Views/FocusShellView.swift — present the panel + reviews
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `@Published var isDesignPanelPresented` in `WorkspaceModel` and a `.sheet(isPresented:)` presenting `DesignPanelView` (preferredColorScheme `.dark`) → app/Sources/FcodeApp/Views/FocusShellView.swift
    - [ ] add a small `Views/DesignTokensReviewView.swift` (old vs proposed swatches, Accept/Discard) and present it with `.sheet(item: $workspace.pendingDesignTokens)` (this is the tiny second-file wiring step)
    - [ ] add a "Design…" button to the top bar or `TaskHeaderView` trailing controls that sets `isDesignPanelPresented`
    - [ ] add a `Focus ▸ Design…` command with a shortcut in `Views/FcodeCommands.swift`
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] the command / button opens the design panel
    - [ ] accepting the staged tokens updates the swatches; discarding leaves them unchanged
    - [ ] `cd app && swift build` succeeds

---

## Phase D — Generate a grounded task list

- [ ] D-1 — Compose a full TASKS.md with DesignTasksMarkdown
  Goal: a pure renderer that turns an array of sections+tasks into a complete
  markdown document, reusing `TaskMarkdownParser.renderBlock(...)` for each task's
  block so the output parses back with `TaskMarkdownParser.parse(...)`.
  Why: generation must produce a file that fcode can immediately drive — so it has
  to speak the exact grammar the parser reads. Reusing the SAME `renderBlock` the
  "Expand"/"Update" features use guarantees round-trip fidelity instead of a
  second, drifting formatter. Keeping this a pure function (no AI, no IO) makes it
  trivially testable and is the safest place to get indentation and the `## Phase`
  headers right before any model output flows through it.
  Prerequisites: A-2.
  Files:
    - app/Sources/FcodeApp/DesignSystem/DesignTasksMarkdown.swift — the document renderer (new)
  Commands:
    - cd app && swift build
  Steps:
    - [ ] define lightweight input structs `GeneratedTask { title; goal; why; files; commands; steps; doneWhen }` and `GeneratedSection { name; tasks }` → app/Sources/FcodeApp/DesignSystem/DesignTasksMarkdown.swift
    - [ ] add `render(title:intro:sections:) -> String` that emits a `# Title`, the intro prose, then per section a `## Name` header
    - [ ] for each task emit `- [ ] Title` followed by `TaskMarkdownParser.renderBlock(baseIndent: 0, ...)` mapping steps to `RenderStep`
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] rendering a sample plan and re-parsing it with `TaskMarkdownParser.parse` yields the same tasks/sections
    - [ ] `cd app && swift build` succeeds

- [ ] D-2 — Create DesignTasksService
  Goal: a structured-JSON AI service that takes the design reference + extracted
  tokens and returns sections of grounded build tasks (title, goal, why, files,
  commands, steps, done-when).
  Why: this is the "make this" workflow, automated and grounded. It mirrors
  `AI/TaskUpdateService.swift` (a `Context`, `LLMSettings.taskUpdateModel` because
  planning a whole build is heavy reasoning, a strict schema, a static `parse`)
  so it slots into the existing AI layer and is testable offline. Feeding it the
  tokens as ground truth is what makes the generated plan reference the real
  design system ("use the `--color-accent` token", exact spacing) instead of
  vague instructions.
  Prerequisites: A-2, D-1.
  Files:
    - app/Sources/FcodeApp/AI/DesignTasksService.swift — the plan generator (new)
  Commands:
    - cd app && swift build
  Steps:
    - [ ] define `struct Context { projectName; referenceKind; referenceHTML; designSystem; candidateFiles }` → app/Sources/FcodeApp/AI/DesignTasksService.swift
    - [ ] add `func generate(_:) async throws -> [DesignTasksMarkdown.GeneratedSection]` using `taskUpdateModel` + `makeClient`
    - [ ] add a static `parse(_ json:)` mapping a `{sections:[{name,tasks:[...]}]}` schema into the generated structs (reuse the `strings(_:)`/steps parsing shape from the other services)
    - [ ] write a system prompt: produce small, ordered, one-file-per-task steps grounded in the tokens and candidate files; no backticks/markdown inside fields
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] a sample structured-output JSON parses into non-empty sections of tasks
    - [ ] `cd app && swift build` succeeds

- [ ] D-3 — Generate and load TASKS.md from the design
  Goal: add `requestDesignTasks()` to the workspace that calls the service,
  renders via `DesignTasksMarkdown`, stages a `PendingDesignTasks` preview, and on
  Accept writes `TASKS.md` (without clobbering an existing one) and loads it.
  Why: this closes the loop — design in, drivable plan out. Staging before writing
  reuses the `PendingTaskUpdate` trust model, and refusing to overwrite an
  existing `TASKS.md` (offer a suffixed name, mirroring how `createStarterTaskList`
  guards) protects the user's work. Loading the result via the existing
  `loadTaskList(from:)` means the generated file immediately pins its first task
  and drives fcode — the payoff of the whole phase.
  Prerequisites: C-4, D-2.
  Files:
    - app/Sources/FcodeApp/WorkspaceModel.swift — generate + stage + write + load
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `struct PendingDesignTasks: Identifiable, Equatable { let markdown: String; let targetURL: URL }` and `@Published var pendingDesignTasks` + an `isGeneratingTasks` guard → app/Sources/FcodeApp/WorkspaceModel.swift
    - [ ] add `requestDesignTasks()`: guard a key + tokens, build `Context` (with `TaskExpansionService.candidateFiles`), call `generate` in a `Task`, render with `DesignTasksMarkdown`, stage it
    - [ ] add `acceptDesignTasks()`: pick a non-clobbering `TASKS.md` path, write it, then `loadTaskList(from:)`; add `discardDesignTasks()`
    - [ ] wire the "Generate tasks" button in `DesignPanelView` (enabled once tokens exist) to `requestDesignTasks()`
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] generating stages a markdown preview without writing a file
    - [ ] Accept writes a parseable `TASKS.md` and loads it so its first task pins
    - [ ] an existing `TASKS.md` is never overwritten
    - [ ] `cd app && swift build` succeeds

---

## Phase E — Iterate on the design over time (stretch)

- [ ] E-1 — Hot-reload the design reference from disk
  Goal: when the attached reference file changes on disk, refresh the preview
  automatically — the same live-reload the task list already gets.
  Why: designs are living artifacts; editing the mockup in another editor should
  update fcode without a manual reattach. The wiring already exists —
  `Editor/FileWatcher.swift` watches the whole project tree and fires the closure
  in `WorkspaceModel` that calls `reloadTaskListIfChangedExternally()`. Adding a
  sibling `reloadDesignIfChangedExternally()` there teaches how that FSEvents
  callback fans out, and the guards (skip while extracting) mirror the task-list
  ones so there's no reload storm.
  Prerequisites: A-4.
  Files:
    - app/Sources/FcodeApp/WorkspaceModel.swift — reload design on external change
  Commands:
    - cd app && swift build
  Steps:
    - [ ] add `private func reloadDesignIfChangedExternally()` that re-reads the tokens JSON + reference and republishes when they differ, guarded by `!isExtractingTokens` → app/Sources/FcodeApp/WorkspaceModel.swift
    - [ ] call it from the existing `fileWatcher` closure alongside `reloadTaskListIfChangedExternally()`
    - [ ] bump a `@Published var designReloadToken` (or re-set `designReference`) so `WebPreview` reloads
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] editing `.fcode/design-system.json` on disk updates the swatches live
    - [ ] editing the reference HTML refreshes the preview
    - [ ] `cd app && swift build` succeeds

- [ ] E-2 — Edit a token inline in the panel
  Goal: let the developer edit a token's value directly in `DesignSwatchView` and
  persist the change to `.fcode/design-system.json`.
  Why: the design system is meant to be *editable*, not just derived. A tiny
  inline edit path (a `TextField` per token → `workspace.updateDesignToken(...)`)
  makes the JSON feel first-class in fcode and closes the iteration loop from the
  UI. It also exercises the write path from C-2's pure view back through the
  workspace to the store, reinforcing the one-source-of-truth pattern.
  Prerequisites: C-2, A-3.
  Files:
    - app/Sources/FcodeApp/Views/DesignSwatchView.swift — inline token editing
  Commands:
    - cd app && swift build
  Steps:
    - [ ] make each token value a `TextField` bound to a local edit buffer, committing on submit → app/Sources/FcodeApp/Views/DesignSwatchView.swift
    - [ ] add `func updateDesignToken(section:name:value:)` in `WorkspaceModel` that mutates `designSystem` and saves via `designStore` (the tiny second-file wiring step)
    - [ ] reflect the edit immediately in the color chip / row
    - [ ] build it → `cd app && swift build`
  Done when:
    - [ ] editing a token value writes it back to `.fcode/design-system.json`
    - [ ] the swatch updates to match the new value
    - [ ] `cd app && swift build` succeeds

---

## Phase F — Tests & polish

- [ ] F-1 — Unit-test the pure design logic
  Goal: cover the parts that must never silently corrupt a file — `DesignSystem`
  Codable round-trip, `DesignTasksMarkdown` → `TaskMarkdownParser.parse` round-trip,
  and the two services' static `parse(_:)` handling of sample JSON.
  Why: these pieces are pure and fast, and they're where a regression would
  quietly produce a broken `TASKS.md` or a lost design system. Testing them in
  `app/Tests/FcodeAppTests/` (beside `TaskMarkdownParserTests.swift`) keeps
  `swift test` green and locks the round-trip guarantees the feature rests on.
  Prerequisites: D-2.
  Files:
    - app/Tests/FcodeAppTests/DesignSystemTests.swift — pure-logic tests (new)
  Commands:
    - cd app && swift test
  Steps:
    - [ ] assert a sample `DesignSystem` encodes then decodes to an equal value → app/Sources/FcodeApp/DesignSystem/DesignSystem.swift
    - [ ] assert `DesignTasksMarkdown.render(...)` re-parses via `TaskMarkdownParser.parse` into the same task titles + sections
    - [ ] assert `DesignTokenExtractionService.parse` and `DesignTasksService.parse` map sample JSON correctly (and throw on empty)
    - [ ] run it → `cd app && swift test`
  Done when:
    - [ ] the new tests pass alongside the existing suite
    - [ ] `cd app && swift test` reports no failures

- [ ] F-2 — Smoke-test the design flow end to end
  Goal: build and run the app, attach an HTML reference, extract tokens, preview,
  and generate a `TASKS.md`, confirming each surface works together.
  Why: the pure parts are unit-tested, but the WebKit preview, sheets, and file
  writes only really prove out in the running app. A quick manual smoke pass
  catches wiring gaps (a sheet that doesn't present, a path that clobbers) that
  tests can't, and confirms the generated task list actually drives fcode.
  Prerequisites: F-1.
  Files:
    - app/Sources/FcodeApp/Views/DesignPanelView.swift — the surface under test
  Commands:
    - cd app && swift build
    - cd app && make app && open build/fcode.app
  Steps:
    - [ ] build and launch → `cd app && make app && open build/fcode.app`
    - [ ] attach an HTML mockup, confirm it renders in `WebPreview` beside the swatches
    - [ ] extract tokens, review, Accept, and confirm `.fcode/design-system.json` appears
    - [ ] generate tasks, Accept, and confirm the new `TASKS.md` loads and pins its first task
  Done when:
    - [ ] the full attach → extract → preview → generate loop works in the running app
    - [ ] `cd app && swift build` and `cd app && swift test` are both green
