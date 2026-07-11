# Phase 15 — Living task list (update tasks while you work)

Close the loop. Today fcode is mostly one‑directional: the task list drives the
human. But the reason to keep a human this close to the loop is the *reverse*
flow — as they work, they learn things the plan didn't know, and the plan
should absorb that immediately. This phase adds a **prompt‑driven task update**:
type an instruction ("split step 3", "the API moved to `client.ts`, fix the
files", "add a follow‑up task to handle the reconnect case", "mark what I just
did as done"), optionally **select code in the editor as context**, and the AI
revises the pinned task (or appends a new one) in place — losslessly, reviewed,
non‑blocking, so you keep going.

Because this is heavier reasoning than a line fill (it rewrites a whole task
against real code and the rest of the list), it runs on a **dedicated large
model** the user can pick separately from the everyday model.

Design notes, grounded in the current code:

- Mirror `AI/TaskExpansionService.swift` for the service shape (structured
  JSON output, `LLMSettings.makeClient`, a `Context` struct).
- Reuse the staging + review pattern: `WorkspaceModel.PendingInlineEdit` +
  `Views/InlineEditReviewView.swift` are the template for a stage‑then‑
  Accept/Discard flow.
- Apply losslessly with `Tasks/TaskMarkdownParser.swift` —
  `replaceDetailBlock` already exists for "revise"; add an `insertTask` for
  "append". Steps carry a `done` flag (`RenderStep.done`), so a revise can
  check off completed steps.
- Selection context comes from `EditorBridge.currentSelection()` /
  `hasExplicitSelection` (see `Editor/FocusEditorView.swift`).

Work top‑down: each task edits ONE file so "Type out task" stays clean.

---

## Phase A — Large model + the update service

- [ ] A-1 — Add a dedicated "task update" (large) model setting
  Goal: let the user choose a bigger model for task updates, separate from the
  everyday model, with a sensible large default per provider.
  Why: rewriting a whole task against selected code and the surrounding list is
  the most demanding reasoning fcode does; a flagship model gives noticeably
  better edits. Keeping it a *separate* setting means cheap models can still
  drive line fills and expansion while updates use the heavy one.
  Files:
    - app/Sources/FcodeApp/LLM/LLMSettings.swift — add task-update model accessors
  Steps:
    - [ ] add `static func taskUpdateModel(for:userDefaults:)` that reads a new key and falls back to the provider's large default → app/Sources/FcodeApp/LLM/LLMSettings.swift
    - [ ] add `setTaskUpdateModel(_:for:userDefaults:)` mirroring `setModel`
    - [ ] in `LLM/LLMClient.swift`, add `LLMProvider.largeDefaultModel` (e.g. the provider's flagship) and `taskModelStorageKey`
  Done when:
    - [ ] `LLMSettings.taskUpdateModel(for:)` returns the stored value or the large default
    - [ ] the everyday `model(for:)` is unchanged and independent

- [ ] A-2 — Create TaskUpdateService
  Goal: a new AI service that takes the current task, a natural‑language
  instruction, and optional selected code, and returns a structured revision:
  either an edited version of this task or a brand‑new follow‑up task.
  Why: this is the brain of the loop. Modeling it on `TaskExpansionService`
  (structured JSON, strict schema) keeps outputs parseable and lossless‑ready,
  and returning step `done` flags is what lets "mark what I did as done" work.
  Files:
    - app/Sources/FcodeApp/AI/TaskUpdateService.swift — new service (new)
  Steps:
    - [ ] define `Context` { projectName, taskTitle, currentBlock, instruction, selectionPath, selectionCode, siblingTitles, candidateFiles }
    - [ ] define `Revision` { mode: revise|append, summary, title (for append), goal, why, prerequisites, files, commands, steps:[{text,files,done}], doneWhen }
    - [ ] `func update(_:) async throws -> Revision` using `LLMSettings.taskUpdateModel` + `makeClient`, with a strict JSON schema like TaskExpansionService.schema plus `mode`, `summary`, and per‑step `done`
    - [ ] system prompt: revise the ONE task to reflect the instruction + code; keep fcode's label format; may check off finished steps; choose `append` only when the work is clearly a new task
  Done when:
    - [ ] calling `update` returns a populated `Revision` for a sample instruction
    - [ ] `mode`, `summary`, and step `done` flags round‑trip out of the JSON

---

## Phase B — Lossless apply (parser + model)

- [ ] B-1 — Add insertTask to the markdown parser
  Goal: a lossless rewrite that inserts a new `- [ ]` task (with its indented
  block) immediately after a given task's block, matching its indentation and
  section.
  Why: "append a follow‑up task" must not disturb the rest of the file.
  `replaceDetailBlock` already handles revise; this is its sibling for adding a
  task, and it needs the same block‑end logic so it lands in the right place.
  Files:
    - app/Sources/FcodeApp/Tasks/TaskMarkdownParser.swift — add `insertTask(afterTaskLineIndex:title:block:in:)`
  Steps:
    - [ ] compute the insert point with the existing `blockEnd` helper (end of the anchor task's block)
    - [ ] build the new task line `- [ ] <title>` at the anchor's indent, followed by the pre‑indented `block`
    - [ ] splice it in and return the joined markdown (byte‑for‑byte elsewhere)
    - [ ] add a round‑trip test in `app/Tests/FcodeAppTests/TaskMarkdownParserTests.swift`
  Done when:
    - [ ] inserting after a task adds a parseable new task in the same section
    - [ ] the new test passes and surrounding lines are untouched

- [ ] B-2 — Wire requestTaskUpdate + staging into WorkspaceModel
  Goal: gather context (current task block, editor selection, sibling task
  titles, candidate files), call `TaskUpdateService`, and stage the result as a
  `PendingTaskUpdate` for review — plus accept/discard that apply it losslessly.
  Why: this connects UI → AI → file. Staging (not auto‑writing) keeps the human
  in control, exactly like `PendingInlineEdit`. Accept routes to
  `replaceDetailBlock` (revise) or `insertTask` (append), then saves and
  reparses like `expandCurrentTask` already does.
  Files:
    - app/Sources/FcodeApp/WorkspaceModel.swift — `requestTaskUpdate(instruction:)`, `PendingTaskUpdate`, accept/discard
  Steps:
    - [ ] add `@Published var pendingTaskUpdate` and `@Published private(set) var isUpdatingTask`
    - [ ] `func requestTaskUpdate(instruction:)`: build `TaskUpdateService.Context` using `currentTask`, `editorBridge.currentSelection()` when `hasExplicitSelection`, sibling titles from `taskList`, and `TaskExpansionService.candidateFiles`
    - [ ] on success, render the block with `TaskMarkdownParser.renderBlock` (preserving checked steps like `expandCurrentTask`) and stage it
    - [ ] `acceptTaskUpdate()`: apply via `replaceDetailBlock` or `insertTask`, `write` to `sourceURL`, set `taskMarkdown`, reparse with `TaskMarkdownParser.parse`
    - [ ] `discardTaskUpdate()` clears the staged edit
  Done when:
    - [ ] a revise updates the pinned task's block on Accept and re‑pins correctly
    - [ ] an append adds a new task after the current one on Accept
    - [ ] guards prevent re‑entry while `isUpdatingTask` (like the AI‑fill guards)

---

## Phase C — The in‑the‑loop UI

- [ ] C-1 — Task update prompt bar
  Goal: a compact, non‑modal input that sits in the task panel: an instruction
  text field, a context chip showing the current selection (`file.swift · 12
  lines`) when there is one, a model hint, and a submit (⏎) button.
  Why: the loop only works if updating is frictionless and stays next to the
  work. A slim inline bar (not a sheet) lets the user fire an update and keep
  typing, matching fcode's "one surface, always in context" feel.
  Files:
    - app/Sources/FcodeApp/Views/TaskUpdateBar.swift — the prompt input (new)
  Steps:
    - [ ] a `TextField` bound to a local `@State instruction`, submit on ⏎ calling `workspace.requestTaskUpdate(instruction:)`
    - [ ] show a context chip from `workspace.editorBridge` selection (path + line count) with a toggle to include/exclude it
    - [ ] show a small "via <task update model>" hint and a spinner while `workspace.isUpdatingTask`
  Done when:
    - [ ] typing an instruction and pressing ⏎ triggers an update request
    - [ ] the chip appears only when code is selected and reflects the file + line count

- [ ] C-2 — Surface the bar in the task panel
  Goal: add an "Update task ✎" button to the pinned task's controls that toggles
  the `TaskUpdateBar`, and keep it available in both the banner and panel
  layouts.
  Why: this is the entry point users see. It belongs beside Expand/Type‑out so
  the three task‑level AI actions live together.
  Files:
    - app/Sources/FcodeApp/Views/TaskHeaderView.swift — add the toggle + embed the bar
  Steps:
    - [ ] add `@State private var isUpdating` and a button in `trailing` (or near the AI/expand button)
    - [ ] render `TaskUpdateBar(workspace:)` under the task when toggled
    - [ ] help text explaining selection‑as‑context and the large model
  Done when:
    - [ ] the button reveals/hides the bar in the panel layout
    - [ ] the bar reads the current selection as context

- [ ] C-3 — Review the proposed task change before applying
  Goal: a review view that shows the staged `PendingTaskUpdate` — the current
  task markdown vs the proposed markdown (and, for append, the new task) — with
  Accept / Discard, plus the AI's one‑line summary.
  Why: the human must approve edits to their own plan. Presenting a clear
  old→new diff (the same trust model as `InlineEditReviewView` for code) is what
  makes "constantly updating" safe rather than scary.
  Files:
    - app/Sources/FcodeApp/Views/TaskUpdateReviewView.swift — old/new task diff + Accept/Discard (new)
  Steps:
    - [ ] two‑column (or stacked) markdown comparison of `pendingTaskUpdate.original` vs `.proposed`
    - [ ] show `.summary` and the `mode` (Revise / New task)
    - [ ] Accept → `workspace.acceptTaskUpdate()`, Discard → `workspace.discardTaskUpdate()`
    - [ ] present it from `FocusShellView` when `workspace.pendingTaskUpdate != nil` (mirror the pending‑inline‑edit presentation)
  Done when:
    - [ ] accepting writes the change to the source markdown and re‑pins
    - [ ] discarding leaves the file untouched

- [ ] C-4 — Command + settings for the large model
  Goal: a keyboard shortcut/menu item to open the update bar (⌥⌘U — "Update
  Task with AI…") and a Settings picker for the task‑update model.
  Why: power users drive fcode from the keyboard, and the large‑model choice
  needs a home in Settings next to the everyday model.
  Files:
    - app/Sources/FcodeApp/Views/SettingsView.swift — add the "Task update model" field
  Steps:
    - [ ] in `Views/FcodeCommands.swift`, add a `Focus ▸ Update Task with AI…` command (⌥⌘U) that toggles the bar
    - [ ] in Settings, add a text field bound to `LLMSettings.taskUpdateModel` for the active provider, with the large default as placeholder
    - [ ] note in the UI that this model is used only for task updates
  Done when:
    - [ ] ⌥⌘U opens the update bar focused
    - [ ] the Settings field persists a per‑provider task‑update model

---

## Phase D — Keep it flowing + tests

- [ ] D-1 — Make it a real loop
  Goal: after an update is accepted, keep the bar open and refocused with a
  brief inline confirmation of the summary, and snapshot the selection at
  invoke time so the context can't shift mid‑request.
  Why: "constantly just update the tasks" means the second, third, fourth update
  should be as cheap as the first — no reopening, no losing your place — and the
  captured‑at‑submit selection avoids surprising context if the cursor moves.
  Files:
    - app/Sources/FcodeApp/Views/TaskUpdateBar.swift — persistence + confirmation
  Steps:
    - [ ] clear only the text field on success, keep the bar open and focused
    - [ ] show the last summary as a subtle inline note
    - [ ] capture the selection snapshot in `requestTaskUpdate` at call time
  Done when:
    - [ ] you can fire several updates in a row without reopening anything
    - [ ] a moving cursor doesn't change an in‑flight request's context

- [ ] D-2 — Tests for the loop's pure parts
  Goal: unit‑test the lossless insert and the service's response parsing.
  Why: the parser rewrites and the JSON parsing are the parts that must never
  silently corrupt the task file; they're pure and fast to test.
  Files:
    - app/Tests/FcodeAppTests/TaskMarkdownParserTests.swift — insertTask + revision parsing tests
  Steps:
    - [ ] `insertTask` after the first task yields a well‑formed, parseable list with the new task in the right section
    - [ ] a sample `TaskUpdateService` JSON parses into a `Revision` with mode/summary/steps(done) intact
    - [ ] `swift test` is green
  Done when:
    - [ ] both new tests pass alongside the existing suite
    - [ ] `cd app && swift test` reports no failures
