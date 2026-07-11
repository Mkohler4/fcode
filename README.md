# fcode

> Focused coding. Zoom back in.

fcode is a deliberately tiny macOS coding surface for when you've vibe-coded
yourself so far out that you no longer understand your own repo. Instead of a
full IDE with a file tree and a thousand panels, fcode shows you exactly one
thing at a time:

- **Top:** the current task, always pinned, from an imported markdown task list.
- **Center:** one focused code editor — the file you're working on. No tree.
- **Bottom:** a collapsible integrated terminal scoped to your project.
- **Inline AI:** select a comment or pseudo-code block, press the shortcut, and
  the AI writes *just that small piece* — not the whole file.

It reuses [`gunk`](../gunk)'s glass design system and LLM client, so a provider
key you already configured in gunk works here too.

## Run it

```bash
cd app
make run        # build + launch the SwiftPM executable
# or
make app        # wrap it in a .app bundle (build/fcode.app)
```

Requires the macOS 26 SDK (Xcode 26 toolchain).

## The focused loop

1. **Open a project** (defaults to importing `gunk`).
2. **Import a task list** — any markdown file with `- [ ]` checkboxes — or press
   **Create Starter Task List** to drop a `TASKS.md` template into the project.
   The first unchecked item is pinned at the top as your current task.
3. The pinned task tells you **what to do**: the goal, THE next concrete step,
   the exact files (tap to open) and commands (tap to run), a checkable plan,
   acceptance criteria, and a per-task notes scratchpad.
4. **Terse task?** Pin it and press **✦ Expand with AI** (⇧⌘E) to turn one line
   into a full step-by-step plan, grounded in your repo's file index, written
   back into the source markdown so it stays portable.
5. **Open one file** with Quick Open (⌘O), fuzzy-matched (recent files first).
6. **Write a comment or pseudo-code**, select it, and press **⌘Return**; the AI
   drafts just that piece and you **Accept/Discard** it in a diff preview.
7. **Run commands** in the bottom terminal, or one-click a task's commands.
8. **Tick the steps and Done-when** as you go, then **Done** (⇧⌘Return). fcode
   rewrites the source markdown losslessly and pins the next task.

## Task-list format

fcode reads any markdown checklist. Each `- [ ]` is a task; the indented block
beneath it becomes a structured, actionable plan. These section labels are
understood (all optional):

```markdown
- [ ] Add a /health endpoint
  Goal: expose a liveness check the load balancer can poll.
  Files:
    - src/server/routes.ts — register the route
    - src/server/health.ts — the handler
  Commands:
    - npm test
    - npm run dev
  Steps:
    - [ ] add the health handler returning { ok: true }
    - [ ] register GET /health in routes.ts
  Done when:
    - [ ] GET /health returns 200 { ok: true }
    - [ ] tests pass
  Notes: free text scratchpad (kept in the app, per task).
```

- **Goal** — one sentence shown under the task title.
- **Files** — the leading path on each bullet becomes a button that opens the
  file; trailing prose (e.g. `— the handler`, `(new)`) is a tooltip. A file
  that doesn't exist yet shows a **Create & open** chip that scaffolds it (and
  any parent directories) and opens it — no more "Not created yet" dead-ends.
- **Commands** — each bullet becomes a button that runs in the project terminal.
- **Steps** / **Done when** — `- [ ]` items you tick off; ticking rewrites just
  that line in the source markdown. The next unchecked step is surfaced as NEXT.
- **Why**, **Prerequisites**, **Tests** — extra context shown in the full plan.
- **Notes** — a per-task scratchpad persisted by the app across relaunches.

### Per-step files & commands (the task navigates you)

A step can name the exact file(s) and command(s) *that step* touches with a
trailing `→` (ASCII ` -> ` also works). Bare tokens are files; backtick-wrapped
tokens are commands:

```markdown
Steps:
  - [ ] edit the survey prompt → engine/src/decompose/survey.ts, `bun test`
  - [ ] re-record the affected tape → engine/test/fixtures/*/recorded-trace.json
```

The current step's files become the **primary** open-buttons in the pinned
task, so the file you need is one click away (or already open). A glob like
`fixtures/*/expected.json` that matches several files opens the picker scoped to
those matches instead of failing. Toggle the **eye** icon to **auto-open** a
step's file whenever the step becomes current. Per-step refs round-trip through
the markdown and survive check-off losslessly, and **Expand with AI** emits them
where it makes sense.

## Browsing files (not just searching)

Quick Open (⌘O) is both a search field *and* a browser. Type to fuzzy-match by
name; leave it empty to browse sections — **This task** (the current task's
files, with NEW badges for ones to create), **Open** (the file you're on),
**Recent**, and **All files** grouped by folder. Drill into a folder with `→`
(or Return) and back out with `←`; arrows + Return navigate everything,
keyboard-first, still a single overlay — never a permanent file tree.

## Type out the task (guided typing)

Don't want to write the task yourself, but don't want the AI to just do it for
you either? **Type out the task**: the AI works out the change, then *you type it
in* to learn the system through your fingers. The change drops into the file with
the **new lines greyed out** — you type those, character by character, while the
unchanged code stays put and the caret skips over it. Only the *new changes* are
typed, never the whole file. A slim heads-up bar shows live **WPM**, **accuracy**,
and progress; it's lenient (mistakes never block you), and **Finish** or
**Cancel** end the session.

Where to start it:

- **⌨️ button on the pinned task** (or **Focus ▸ Type Out Task**, ⌃⌘T) — the AI
  edits the current task's file (creating it first if it's a `(new)` file) and
  hands you only the new lines to type.
- **Type it yourself** — when the inline AI drafts code for a selection, the
  review offers it as a third option (besides Accept/Discard) so you type the
  snippet instead of pasting it.

### Propose your own edit (⌘I)

You're not locked to the AI's suggestion. Press **⌘I** mid-session to flip into
**Your edit** mode and type code the AI never proposed — it's inserted for real
and tinted in the accent color, while the remaining greyed suggestion slides down
to make room. So the file reads as a live authorship diff:

- **greyed** = AI proposed, not typed yet
- **normal** = AI proposed, you typed it
- **accent** = your own addition

**Esc** resumes tracing the rest. Your own characters don't count toward WPM/accuracy
(you're not racing yourself); the HUD shows a `TRACING` / `YOUR EDIT` pill and a
`YOURS` counter. While typing, **↑/↓** and **Page Up/Down** scroll the file
(the caret stays pinned to the trace).

See your best WPM, average accuracy, and recent sessions under
**Focus ▸ Typing Stats…**.

Plain numbered/bulleted steps (`1.` / `-`) from hand-authored lists still
render — they just show read-only until you make them `- [ ]` checkboxes (the
**Expand with AI** action rewrites a task into the checkbox form above).

See `../tasks/phase-14-module-architect.md` for a dense real-world example.

## Layout

```
app/Sources/FcodeApp/
  FcodeApp.swift            SwiftUI @main entry
  Design/                   ported from gunk (Brand*, Glass*, components)
  LLM/                      ported from gunk (LLMClient + providers + Keychain)
  Project/ProjectStore.swift
  Tasks/                    structured TaskList + lossless markdown parser
  Editor/                   NSTextView-backed editor + Quick Open
  AI/                       InlineAIService + TaskExpansionService (expand task)
  Terminal/TerminalRunner.swift
  Views/                    FocusShellView, TaskHeaderView, TaskFormatHelpView,
                            InlineEditReviewView, TerminalView, Settings
```
