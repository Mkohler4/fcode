import XCTest
@testable import FcodeApp

final class TaskMarkdownParserTests: XCTestCase {
  private let url = URL(fileURLWithPath: "/tmp/tasks.md")

  func testParsesCheckboxesAndCurrentTask() {
    let markdown = """
    # Plan

    ## Engine
    - [x] set up the package
    - [ ] write the parser
    - [ ] wire the shell
    """

    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertEqual(list.tasks.count, 3)
    XCTAssertEqual(list.completedCount, 1)
    XCTAssertEqual(list.currentTask?.title, "write the parser")
    XCTAssertEqual(list.currentTask?.section, "Engine")
  }

  func testSetDoneRewritesOnlyThatLinePreservingIndent() {
    let markdown = "- [ ] alpha\n  - [ ] beta\n- [ ] gamma"
    let updated = TaskMarkdownParser.setDone(true, lineIndex: 1, in: markdown)
    XCTAssertEqual(updated, "- [ ] alpha\n  - [x] beta\n- [ ] gamma")
  }

  func testCollectsMultilineDetailBlockPreservingBreaks() {
    let markdown = """
    ## Capture baselines
    - [ ] Capture the SaaS/app funnel
      Run the engine with --trace against a SaaS-style repo.
      Then write where it collapses.
    - [ ] Next task
    """

    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertEqual(list.tasks.count, 2)
    XCTAssertEqual(list.tasks[0].title, "Capture the SaaS/app funnel")
    XCTAssertEqual(
      list.tasks[0].details,
      "Run the engine with --trace against a SaaS-style repo.\nThen write where it collapses."
    )
    XCTAssertEqual(list.tasks[0].summary, "Run the engine with --trace against a SaaS-style repo.")
    XCTAssertTrue(list.tasks[0].hasExpandableDetails)
    XCTAssertNil(list.tasks[1].details)
  }

  func testDetailDedentsAndKeepsNestedBulletsAndBlankLines() {
    let markdown = """
    - [ ] T-14.2 — Seed suppression
      Goal: present high-fan-in files as shared infra.
      Files:
        - engine/src/analyze/graphClustering.ts
        - engine/src/ingest/repoMap.ts

      Done when: app-themeprovider floor enforced.
    """
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    let expected = """
    Goal: present high-fan-in files as shared infra.
    Files:
      - engine/src/analyze/graphClustering.ts
      - engine/src/ingest/repoMap.ts

    Done when: app-themeprovider floor enforced.
    """
    XCTAssertEqual(list.tasks.first?.details, expected)
  }

  func testDescriptionStopsAtBlankThenUnindentedProse() {
    let markdown = "- [ ] Task\n  detail line\n\nunrelated prose"
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertEqual(list.tasks.first?.details, "detail line")
  }

  func testSetDoneIsLosslessForNonTaskLines() {
    let markdown = "intro text\n- [ ] do it\nmore text"
    let updated = TaskMarkdownParser.setDone(true, lineIndex: 1, in: markdown)
    XCTAssertEqual(updated, "intro text\n- [x] do it\nmore text")
  }

  // MARK: Structured plan

  func testParsesStructuredSections() {
    let markdown = """
    - [ ] T-1 — Build the thing
      Goal: make the thing exist and be tested.
      Files:
        - src/thing.ts — the implementation
        - src/thing.test.ts
      Commands:
        - bun test
        - `bun run eval`
      Steps:
        - [ ] sketch the API
        - [x] write the happy path
      Done when:
        - [ ] tests pass
        - [ ] CHANGELOG updated
    - [ ] T-2 — Next
    """

    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertEqual(list.tasks.count, 2)

    let task = list.tasks[0]
    XCTAssertEqual(task.goal, "make the thing exist and be tested.")
    XCTAssertEqual(task.files.map(\.path), ["src/thing.ts", "src/thing.test.ts"])
    XCTAssertEqual(task.files.first?.note, "the implementation")
    XCTAssertEqual(task.commands, ["bun test", "bun run eval"])
    XCTAssertEqual(task.steps.map(\.text), ["sketch the API", "write the happy path"])
    XCTAssertTrue(task.steps.allSatisfy(\.isCheckable))
    XCTAssertEqual(task.steps[1].isDone, true)
    XCTAssertEqual(task.doneWhen.map(\.text), ["tests pass", "CHANGELOG updated"])
    XCTAssertTrue(task.hasStructuredPlan)
    XCTAssertEqual(task.summary, "make the thing exist and be tested.")
    XCTAssertEqual(task.nextStep?.text, "sketch the API")
    XCTAssertFalse(task.acceptanceSatisfied)
  }

  func testSubtaskLineIndexTogglesLosslessly() {
    let markdown = """
    - [ ] T-1 — Build the thing
      Steps:
        - [ ] first
        - [ ] second
    """
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    let firstStep = list.tasks[0].steps[0]
    let updated = TaskMarkdownParser.setDone(true, lineIndex: firstStep.lineIndex, in: markdown)
    XCTAssertEqual(
      updated,
      """
      - [ ] T-1 — Build the thing
        Steps:
          - [x] first
          - [ ] second
      """
    )
  }

  func testNestedCheckboxesAreSubtasksNotTasks() {
    let markdown = """
    - [ ] Parent
      Steps:
        - [ ] child a
        - [ ] child b
    - [ ] Sibling
    """
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertEqual(list.tasks.count, 2)
    XCTAssertEqual(list.tasks.map(\.title), ["Parent", "Sibling"])
    XCTAssertEqual(list.tasks[0].steps.count, 2)
  }

  func testAcceptanceSatisfiedWhenAllDoneWhenChecked() {
    let markdown = """
    - [ ] T
      Done when:
        - [x] a
        - [x] b
    """
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertTrue(list.tasks[0].acceptanceSatisfied)
  }

  func testReplaceDetailBlockSwapsPlanLosslessly() {
    let markdown = """
    intro
    - [ ] T-1 — terse task
      old blob of text
    - [ ] T-2 — keep me
      keep this detail
    """
    let block = TaskMarkdownParser.renderBlock(
      baseIndent: 0,
      goal: "do it well",
      files: ["src/a.ts"],
      commands: ["bun test"],
      steps: [TaskMarkdownParser.RenderStep(text: "step one")],
      doneWhen: ["it works"]
    )
    let updated = TaskMarkdownParser.replaceDetailBlock(taskLineIndex: 1, with: block, in: markdown)
    XCTAssertEqual(
      updated,
      """
      intro
      - [ ] T-1 — terse task
        Goal: do it well
        Files:
          - src/a.ts
        Commands:
          - bun test
        Steps:
          - [ ] step one
        Done when:
          - [ ] it works
      - [ ] T-2 — keep me
        keep this detail
      """
    )
  }

  func testInsertTaskAddsParseableTaskInSameSection() {
    let markdown = """
    ## Phase A
    - [ ] A-1 — first
      Goal: do the first thing.
    - [ ] A-2 — second
    """
    let block = TaskMarkdownParser.renderBlock(
      baseIndent: 0,
      goal: "handle the follow-up",
      files: ["src/b.ts"],
      commands: [],
      steps: [TaskMarkdownParser.RenderStep(text: "do it")],
      doneWhen: ["it works"]
    )
    // A-1 is line index 1 (line 0 is the heading).
    let updated = TaskMarkdownParser.insertTask(
      afterTaskLineIndex: 1,
      title: "A-1b — follow up",
      block: block,
      in: markdown
    )
    let list = TaskMarkdownParser.parse(updated, sourceURL: url)
    XCTAssertEqual(list.tasks.map(\.title), ["A-1 — first", "A-1b — follow up", "A-2 — second"])

    let inserted = list.tasks[1]
    XCTAssertEqual(inserted.section, "Phase A")
    XCTAssertEqual(inserted.goal, "handle the follow-up")
    XCTAssertEqual(inserted.files.map(\.path), ["src/b.ts"])
    XCTAssertEqual(inserted.steps.map(\.text), ["do it"])

    // The anchor task and its sibling are preserved untouched.
    XCTAssertEqual(list.tasks[0].goal, "do the first thing.")
    XCTAssertEqual(list.tasks[2].section, "Phase A")
  }

  func testRoundTripParsesRenderedBlock() {
    let block = TaskMarkdownParser.renderBlock(
      baseIndent: 0,
      goal: "ship it",
      files: ["src/a.ts"],
      commands: ["make test"],
      steps: [
        TaskMarkdownParser.RenderStep(text: "one"),
        TaskMarkdownParser.RenderStep(text: "two")
      ],
      doneWhen: ["green"]
    )
    let markdown = "- [ ] T\n\(block)"
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    let task = list.tasks[0]
    XCTAssertEqual(task.goal, "ship it")
    XCTAssertEqual(task.files.map(\.path), ["src/a.ts"])
    XCTAssertEqual(task.commands, ["make test"])
    XCTAssertEqual(task.steps.map(\.text), ["one", "two"])
    XCTAssertEqual(task.doneWhen.map(\.text), ["green"])
  }

  // MARK: Per-step file / command refs

  func testParsesPerStepFileAndCommandRefs() {
    let markdown = """
    - [ ] T-1 — Build the thing
      Steps:
        - [ ] edit the prompt → src/decompose/survey.ts, `bun test`
        - [ ] plain step with no refs
        - [ ] two files → src/a.ts, src/b.ts
    """
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    let steps = list.tasks[0].steps
    XCTAssertEqual(steps.count, 3)

    XCTAssertEqual(steps[0].text, "edit the prompt")
    XCTAssertEqual(steps[0].files.map(\.path), ["src/decompose/survey.ts"])
    XCTAssertEqual(steps[0].commands, ["bun test"])

    XCTAssertEqual(steps[1].text, "plain step with no refs")
    XCTAssertTrue(steps[1].files.isEmpty)
    XCTAssertTrue(steps[1].commands.isEmpty)

    XCTAssertEqual(steps[2].files.map(\.path), ["src/a.ts", "src/b.ts"])
  }

  func testAsciiArrowAlsoParses() {
    let markdown = """
    - [ ] T
      Steps:
        - [ ] do it -> engine/src/x.ts
    """
    let list = TaskMarkdownParser.parse(markdown, sourceURL: url)
    XCTAssertEqual(list.tasks[0].steps[0].text, "do it")
    XCTAssertEqual(list.tasks[0].steps[0].files.map(\.path), ["engine/src/x.ts"])
  }

  func testNavFilesPrefersStepFilesThenTaskFiles() {
    let markdown = """
    - [ ] T
      Files:
        - task/level.ts
      Steps:
        - [ ] first → step/one.ts
        - [ ] second
    """
    let task = TaskMarkdownParser.parse(markdown, sourceURL: url).tasks[0]
    XCTAssertEqual(task.navFiles.map(\.path), ["step/one.ts"])

    let markdownNoStepFile = """
    - [ ] T
      Files:
        - task/level.ts
      Steps:
        - [ ] just a step
    """
    let task2 = TaskMarkdownParser.parse(markdownNoStepFile, sourceURL: url).tasks[0]
    XCTAssertEqual(task2.navFiles.map(\.path), ["task/level.ts"])
  }

  func testTogglingStepWithRefsIsLossless() {
    let markdown = """
    - [ ] T
      Steps:
        - [ ] edit it → src/a.ts, `bun test`
    """
    let step = TaskMarkdownParser.parse(markdown, sourceURL: url).tasks[0].steps[0]
    let updated = TaskMarkdownParser.setDone(true, lineIndex: step.lineIndex, in: markdown)
    XCTAssertEqual(
      updated,
      """
      - [ ] T
        Steps:
          - [x] edit it → src/a.ts, `bun test`
      """
    )
  }

  func testRenderBlockEmitsAndRoundTripsPerStepFiles() {
    let block = TaskMarkdownParser.renderBlock(
      baseIndent: 0,
      goal: "g",
      files: [],
      commands: [],
      steps: [
        TaskMarkdownParser.RenderStep(text: "edit", files: ["src/a.ts"], commands: ["bun test"]),
        TaskMarkdownParser.RenderStep(text: "plain")
      ],
      doneWhen: []
    )
    XCTAssertTrue(block.contains("- [ ] edit → src/a.ts, `bun test`"))

    let list = TaskMarkdownParser.parse("- [ ] T\n\(block)", sourceURL: url)
    let steps = list.tasks[0].steps
    XCTAssertEqual(steps[0].text, "edit")
    XCTAssertEqual(steps[0].files.map(\.path), ["src/a.ts"])
    XCTAssertEqual(steps[0].commands, ["bun test"])
    XCTAssertEqual(steps[1].text, "plain")
  }
}

final class TaskUpdateServiceTests: XCTestCase {
  @MainActor
  func testRevisionParsesModeSummaryAndSteps() throws {
    let json = JSONValue.object([
      "mode": .string("append"),
      "summary": .string("added a follow-up for the reconnect case"),
      "title": .string("A-3 — handle reconnect"),
      "goal": .string("reconnect cleanly after a drop"),
      "why": .string("drops happen in the field"),
      "prerequisites": .string("none"),
      "files": .array([.string("src/client.ts")]),
      "commands": .array([.string("swift test")]),
      "steps": .array([
        .object([
          "text": .string("detect the drop"),
          "files": .array([.string("src/client.ts")])
        ]),
        .object([
          "text": .string("retry with backoff"),
          "files": .array([])
        ])
      ]),
      "done_when": .array([.string("reconnects within 5s")])
    ])

    let revision = try TaskUpdateService.parse(json)
    XCTAssertEqual(revision.mode, .append)
    XCTAssertEqual(revision.summary, "added a follow-up for the reconnect case")
    XCTAssertEqual(revision.title, "A-3 — handle reconnect")
    XCTAssertEqual(revision.goal, "reconnect cleanly after a drop")
    XCTAssertEqual(revision.files, ["src/client.ts"])
    XCTAssertEqual(revision.commands, ["swift test"])
    XCTAssertEqual(revision.steps.count, 2)
    XCTAssertEqual(revision.steps[0].text, "detect the drop")
    XCTAssertEqual(revision.steps[0].files, ["src/client.ts"])
    XCTAssertEqual(revision.steps[1].text, "retry with backoff")
    XCTAssertTrue(revision.steps[1].files.isEmpty)
    XCTAssertEqual(revision.doneWhen, ["reconnects within 5s"])
  }

  @MainActor
  func testRevisionDefaultsToReviseOnUnknownMode() throws {
    let json = JSONValue.object([
      "mode": .string("nonsense"),
      "summary": .string("tweaked step 2"),
      "title": .string("T"),
      "goal": .string("do the thing"),
      "why": .string(""),
      "prerequisites": .string("none"),
      "files": .array([]),
      "commands": .array([]),
      "steps": .array([
        .object(["text": .string("step"), "files": .array([]), "done": .bool(false)])
      ]),
      "done_when": .array([])
    ])
    let revision = try TaskUpdateService.parse(json)
    XCTAssertEqual(revision.mode, .revise)
  }
}

final class TaskToggleTests: XCTestCase {
  private let url = URL(fileURLWithPath: "/tmp/tasks.md")

  func testSetDoneTogglesBothDirections() {
    let markdown = "- [ ] do it"
    let done = TaskMarkdownParser.setDone(true, lineIndex: 0, in: markdown)
    XCTAssertEqual(done, "- [x] do it")
    let undone = TaskMarkdownParser.setDone(false, lineIndex: 0, in: done)
    XCTAssertEqual(undone, "- [ ] do it")
  }

  func testReopeningPreservesTitleAndSiblings() {
    let markdown = "- [x] alpha\n- [ ] beta"
    let updated = TaskMarkdownParser.setDone(false, lineIndex: 0, in: markdown)
    XCTAssertEqual(updated, "- [ ] alpha\n- [ ] beta")
  }
}

final class FileSecretStoreTests: XCTestCase {
  private func tempURL() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("fcode-secrets-\(UUID().uuidString).json")
  }

  func testRoundTripsSecret() throws {
    let url = tempURL()
    defer { try? FileManager.default.removeItem(at: url) }
    let store = FileSecretStore(fileURL: url)

    XCTAssertNil(try store.secret(for: "openai-api-key"))
    try store.setSecret("sk-test-123", for: "openai-api-key")
    XCTAssertEqual(try store.secret(for: "openai-api-key"), "sk-test-123")

    // Survives a fresh instance pointed at the same file.
    let reopened = FileSecretStore(fileURL: url)
    XCTAssertEqual(try reopened.secret(for: "openai-api-key"), "sk-test-123")
  }

  func testClearingRemovesSecret() throws {
    let url = tempURL()
    defer { try? FileManager.default.removeItem(at: url) }
    let store = FileSecretStore(fileURL: url)
    try store.setSecret("sk-test", for: "openai-api-key")
    try store.setSecret(nil, for: "openai-api-key")
    XCTAssertNil(try store.secret(for: "openai-api-key"))
  }
}

final class QuickOpenFilterTests: XCTestCase {
  func testFuzzyFilterRanksFileNameMatchesHigher() {
    let files = [
      QuickOpenFile(url: URL(fileURLWithPath: "/p/src/deep/other.swift"), relativePath: "src/deep/other.swift"),
      QuickOpenFile(url: URL(fileURLWithPath: "/p/Workspace.swift"), relativePath: "Workspace.swift")
    ]
    let results = QuickOpen.filter("works", in: files)
    XCTAssertEqual(results.first?.name, "Workspace.swift")
  }

  func testFuzzyFilterDropsNonSubsequences() {
    let files = [
      QuickOpenFile(url: URL(fileURLWithPath: "/p/a.swift"), relativePath: "a.swift")
    ]
    XCTAssertTrue(QuickOpen.filter("zzz", in: files).isEmpty)
  }
}

final class PathResolverTests: XCTestCase {
  private func file(_ path: String) -> QuickOpenFile {
    QuickOpenFile(url: URL(fileURLWithPath: "/p/" + path), relativePath: path)
  }

  private lazy var index: [QuickOpenFile] = [
    file("engine/src/decompose/survey.ts"),
    file("engine/test/fixtures/library-tooling/expected.json"),
    file("engine/test/fixtures/app-themeprovider/expected.json"),
    file("README.md")
  ]

  func testIsGlob() {
    XCTAssertTrue(PathResolver.isGlob("a/*/b.json"))
    XCTAssertTrue(PathResolver.isGlob("a/?.ts"))
    XCTAssertFalse(PathResolver.isGlob("a/b.ts"))
  }

  func testResolveExactSingle() {
    let resolution = PathResolver.resolve("engine/src/decompose/survey.ts", in: index)
    guard case .single(let f) = resolution else {
      return XCTFail("expected single, got \(resolution)")
    }
    XCTAssertEqual(f.relativePath, "engine/src/decompose/survey.ts")
  }

  func testResolveGlobToMultiple() {
    let resolution = PathResolver.resolve("engine/test/fixtures/*/expected.json", in: index)
    guard case .multiple(let files) = resolution else {
      return XCTFail("expected multiple, got \(resolution)")
    }
    XCTAssertEqual(files.count, 2)
  }

  func testResolveGlobMatchesAcrossSegments() {
    let matches = PathResolver.matches(pattern: "engine/**/expected.json", in: index)
    XCTAssertEqual(matches.count, 2)
  }

  func testResolveMissingForNonexistentPlainPath() {
    let resolution = PathResolver.resolve("docs/tasks/new-baseline.md", in: index)
    guard case .missing(let path) = resolution else {
      return XCTFail("expected missing, got \(resolution)")
    }
    XCTAssertEqual(path, "docs/tasks/new-baseline.md")
  }

  func testResolveUniqueSuffixMatch() {
    let resolution = PathResolver.resolve("survey.ts", in: index)
    guard case .single(let f) = resolution else {
      return XCTFail("expected single, got \(resolution)")
    }
    XCTAssertEqual(f.relativePath, "engine/src/decompose/survey.ts")
  }

  func testNormalizesLeadingDotSlash() {
    let resolution = PathResolver.resolve("./README.md", in: index)
    guard case .single(let f) = resolution else {
      return XCTFail("expected single, got \(resolution)")
    }
    XCTAssertEqual(f.relativePath, "README.md")
  }
}

final class TypingTrainerTests: XCTestCase {
  func testCharStatusesAlignToTarget() {
    var trainer = TypingTrainer(target: "abcd")
    trainer.update(typed: "abxd")
    XCTAssertEqual(trainer.statuses, [.correct, .correct, .incorrect, .correct])
    XCTAssertEqual(trainer.correctCount, 3)
  }

  func testUntypedTrailingCharsAreUntyped() {
    var trainer = TypingTrainer(target: "abcdef")
    trainer.update(typed: "abc")
    XCTAssertEqual(trainer.statuses, [.correct, .correct, .correct, .untyped, .untyped, .untyped])
    XCTAssertEqual(trainer.progress, 0.5, accuracy: 0.0001)
    XCTAssertFalse(trainer.reachedEnd)
  }

  func testAccuracyIsLenientOverTypedCount() {
    var trainer = TypingTrainer(target: "hello")
    trainer.update(typed: "hellp") // 4/5 correct
    XCTAssertEqual(trainer.accuracy, 0.8, accuracy: 0.0001)
  }

  func testWPMUsesCorrectCharsOverFivePerMinute() {
    let start = Date(timeIntervalSince1970: 0)
    var trainer = TypingTrainer(target: String(repeating: "a", count: 50))
    trainer.update(typed: String(repeating: "a", count: 50), now: start)
    // 30 seconds later → 0.5 minutes; 50 correct chars / 5 = 10 words → 20 WPM.
    let later = Date(timeIntervalSince1970: 30)
    XCTAssertEqual(trainer.wpm(now: later), 20, accuracy: 0.0001)
  }

  func testReachedEndWhenTargetLengthTyped() {
    var trainer = TypingTrainer(target: "ab")
    trainer.update(typed: "ab")
    XCTAssertTrue(trainer.reachedEnd)
  }
}

final class TaskSolveDiffTests: XCTestCase {
  /// Helper: the substring of every typeable (new) character, in order.
  private func typedText(_ built: (fullText: String, mask: [Bool])) -> String {
    let chars = Array(built.fullText)
    return String(zip(chars, built.mask).filter { $0.1 }.map { $0.0 })
  }

  func testNewFileMakesEverythingTypeable() {
    let built = TaskSolveService.typeableMask(old: "", new: "line one\nline two")
    XCTAssertEqual(built.fullText, "line one\nline two")
    // Every character of both lines is new (the newline between them is not).
    XCTAssertEqual(typedText(built), "line oneline two")
  }

  func testOnlyAddedLinesAreTypeable() {
    let old = "func a() {}\nfunc c() {}"
    let new = "func a() {}\nfunc b() {}\nfunc c() {}"
    let built = TaskSolveService.typeableMask(old: old, new: new)
    XCTAssertEqual(built.fullText, new)
    // Only the inserted middle line should be typeable.
    XCTAssertEqual(typedText(built), "func b() {}")
  }

  func testChangedLineIsTypeableButUnchangedNeighborsAreNot() {
    let old = "let x = 1\nlet y = 2\nlet z = 3"
    let new = "let x = 1\nlet y = 20\nlet z = 3"
    let built = TaskSolveService.typeableMask(old: old, new: new)
    // Character-level: only the inserted "0" is typed, not the whole line.
    XCTAssertEqual(typedText(built), "0")
  }

  func testOnlyInsertedCharactersWithinAChangedLineAreTypeable() {
    // Adding a word to a line means typing just that word (plus its space).
    let old = "<body className=\"flex flex-col\">"
    let new = "<body className=\"flex flex-col font-sans\">"
    let built = TaskSolveService.typeableMask(old: old, new: new)
    XCTAssertEqual(typedText(built), " font-sans")
  }

  func testIdenticalContentHasNothingToType() {
    let same = "unchanged\ncontent"
    let built = TaskSolveService.typeableMask(old: same, new: same)
    XCTAssertFalse(built.mask.contains(true))
  }

  func testLeadingIndentationIsNotTypeable() {
    // A new indented line: the caret should skip the indent (already in the
    // document) and only require typing the actual content.
    let old = "function f() {\n}"
    let new = "function f() {\n  return 42;\n}"
    let built = TaskSolveService.typeableMask(old: old, new: new)
    // The two leading spaces are not typed — only "return 42;" is.
    XCTAssertEqual(typedText(built), "return 42;")
  }

  func testMaskLengthMatchesFullText() {
    let built = TaskSolveService.typeableMask(old: "a\nb", new: "a\nb\nc")
    XCTAssertEqual(built.mask.count, Array(built.fullText).count)
  }
}

final class TypingStatsStoreTests: XCTestCase {
  private func freshDefaults() -> UserDefaults {
    let name = "fcode-typing-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  func testRecordsAndAggregates() {
    let store = TypingStatsStore(userDefaults: freshDefaults(), key: "k", limit: 100)
    store.record(TypingSession(date: Date(), wpm: 40, accuracy: 0.9, characters: 100, durationMs: 1000))
    store.record(TypingSession(date: Date(), wpm: 60, accuracy: 1.0, characters: 50, durationMs: 500))

    XCTAssertEqual(store.totalSessions, 2)
    XCTAssertEqual(store.bestWPM, 60, accuracy: 0.0001)
    XCTAssertEqual(store.totalCharacters, 150)
    XCTAssertEqual(store.averageAccuracy, 0.95, accuracy: 0.0001)
    // Most recent first.
    XCTAssertEqual(store.sessions().first?.wpm ?? 0, 60, accuracy: 0.0001)
  }

  func testHonorsLimit() {
    let store = TypingStatsStore(userDefaults: freshDefaults(), key: "k", limit: 2)
    for wpm in [10.0, 20.0, 30.0] {
      store.record(TypingSession(date: Date(), wpm: wpm, accuracy: 1, characters: 1, durationMs: 1))
    }
    XCTAssertEqual(store.totalSessions, 2)
    XCTAssertEqual(store.sessions().map(\.wpm), [30, 20])
  }

  func testClearRemovesAll() {
    let store = TypingStatsStore(userDefaults: freshDefaults(), key: "k")
    store.record(TypingSession(date: Date(), wpm: 1, accuracy: 1, characters: 1, durationMs: 1))
    store.clear()
    XCTAssertEqual(store.totalSessions, 0)
  }
}
