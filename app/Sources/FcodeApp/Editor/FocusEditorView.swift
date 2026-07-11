import AppKit
import Highlightr
import SwiftUI

/// A thin handle the workspace uses to read the editor's selection and splice
/// AI-generated code back in, without the editor view owning that logic.
@MainActor
final class EditorBridge {
  weak var textView: NSTextView?
  private(set) var typingSession: EditorTypingSession?

  struct Selection {
    let range: NSRange
    let text: String
    let fullText: String
  }

  /// Whether the user has actually highlighted a range (vs. just a caret). Used
  /// to tell "Fill this selection" apart from "do the whole task", since
  /// `currentSelection()` otherwise silently expands a bare caret to its line.
  var hasExplicitSelection: Bool {
    (textView?.selectedRange().length ?? 0) > 0
  }

  /// The current selection (or the current line if nothing is selected).
  func currentSelection() -> Selection? {
    guard let textView, let storage = textView.textStorage else {
      return nil
    }
    let full = storage.string
    var range = textView.selectedRange()
    if range.length == 0 {
      range = (full as NSString).lineRange(for: range)
    }
    let nsFull = full as NSString
    guard range.location + range.length <= nsFull.length else {
      return nil
    }
    return Selection(
      range: range,
      text: nsFull.substring(with: range),
      fullText: full
    )
  }

  /// Replaces `range` with `code`, keeping undo and the SwiftUI binding in sync.
  func replace(range: NSRange, with code: String) {
    guard let textView, let storage = textView.textStorage else {
      return
    }
    guard textView.shouldChangeText(in: range, replacementString: code) else {
      return
    }
    storage.replaceCharacters(in: range, with: code)
    textView.didChangeText()
    textView.setSelectedRange(NSRange(location: range.location, length: (code as NSString).length))
    textView.scrollRangeToVisible(textView.selectedRange())
  }

  // MARK: Guided typing (type into the file, target shown greyed)

  /// Starts an in-editor typing session: `fullText` replaces `replaceRange`, and
  /// the characters flagged in `typeableMask` are shown greyed for the user to
  /// type (unchanged characters stay as-is, so only *new* changes are typed).
  /// `onChange` streams live stats; `onFinish` fires when every typeable
  /// character has been typed (or the session is finished early).
  func beginTypingSession(
    replaceRange: NSRange,
    fullText: String,
    typeableMask: [Bool],
    onChange: @escaping (EditorTypingSession.Progress) -> Void,
    onFinish: @escaping (TypingSession) -> Void
  ) {
    guard let textView = textView as? FocusTextView else { return }
    let session = EditorTypingSession(
      textView: textView,
      replaceRange: replaceRange,
      fullText: fullText,
      typeableMask: typeableMask,
      onChange: onChange,
      onFinish: { [weak self] result in
        textView.typingKeyHandler = nil
        self?.typingSession = nil
        onFinish(result)
      }
    )
    typingSession = session
    textView.typingKeyHandler = { [weak session] event in
      session?.handle(event) ?? false
    }
    session.start()
  }

  /// Finishes the current session early (records stats for what's typed so far).
  func finishTypingSession() {
    typingSession?.finishNow()
  }

  /// Cancels the session, restoring the originally-selected text.
  func cancelTypingSession() {
    (textView as? FocusTextView)?.typingKeyHandler = nil
    typingSession?.cancel()
    typingSession = nil
  }
}

/// An `NSTextView` that forwards Cmd+Return to the inline-AI trigger and, during
/// a guided-typing session, routes keystrokes to the session handler.
final class FocusTextView: NSTextView {
  var onCommandReturn: (() -> Void)?
  /// Set during a typing session; returns true when it consumes the event.
  var typingKeyHandler: ((NSEvent) -> Bool)?

  override func keyDown(with event: NSEvent) {
    if let typingKeyHandler, typingKeyHandler(event) {
      return
    }
    let isReturn = event.keyCode == 36 || event.keyCode == 76
    if event.modifierFlags.contains(.command), isReturn {
      onCommandReturn?()
      return
    }
    super.keyDown(with: event)
  }
}

/// Drives a "type it yourself" session inside the real editor: the target is
/// placed at the selection and greyed via display-only temporary attributes, so
/// syntax highlighting is untouched. The document always shows the *correct*
/// (target) characters — mistakes only affect the accuracy stat — so the file
/// stays correct while you trace the text.
@MainActor
final class EditorTypingSession {
  /// Live snapshot reported to the UI as the user types.
  struct Progress: Equatable {
    var wpm: Double
    var accuracy: Double
    var progress: Double
    var reachedEnd: Bool
    /// True while the user is writing their own code (not tracing the AI).
    var isFreeMode: Bool = false
    /// Characters the user added themselves (not part of the AI suggestion).
    var ownCharacters: Int = 0
  }

  private weak var textView: NSTextView?
  private let baseLocation: Int
  private let fullText: String
  /// Grows as the user inserts their own characters.
  private var nsFullLength: Int
  private let originalText: String
  private let onChange: (Progress) -> Void
  private let onFinish: (TypingSession) -> Void

  /// The characters the user must type, in order — only the *new* changes.
  private let typeChars: [Character]
  /// The document UTF-16 offset (absolute) of each not-yet-typed typeable char.
  /// Shifts right when the user inserts their own text earlier in the document.
  private var typePositions: [Int]
  /// UTF-16 length of each typeable char (almost always 1).
  private let typeLengths: [Int]

  private var trainer: TypingTrainer
  private var typed = ""
  private(set) var isActive = true

  /// Whether the user is currently writing their own code vs. tracing the AI.
  private var isFreeMode = false
  /// Total of the user's own characters added across the session (for stats).
  private var ownCharacters = 0
  /// UTF-16 lengths of the user's own chars in the *current* free run, so
  /// backspace pops them off without ever eating committed AI text.
  private var freeRun: [Int] = []
  /// Extra free characters appended after the last typeable char (the caret's
  /// tail position has to account for them since no typePosition tracks them).
  private var tailFreeLength = 0

  private let ghostColor = NSColor(BrandColors.textTertiary)
  private let ownColor = NSColor(BrandColors.accent)

  /// Highlightr colors asynchronously, which lands *after* we apply the grey
  /// ghost and overwrites it — so the "to type" text ends up syntax-colored
  /// instead of grey. This delegate lets us re-grey the untyped characters right
  /// after each highlight pass so suggested text stays grey.
  private weak var codeStorage: CodeAttributedString?
  private let ghostReapplier = GhostReapplier()

  init(
    textView: NSTextView,
    replaceRange: NSRange,
    fullText: String,
    typeableMask: [Bool],
    onChange: @escaping (Progress) -> Void,
    onFinish: @escaping (TypingSession) -> Void
  ) {
    self.textView = textView
    self.baseLocation = replaceRange.location
    self.fullText = fullText
    self.nsFullLength = (fullText as NSString).length
    self.originalText = (textView.string as NSString).substring(with: replaceRange)
    self.onChange = onChange
    self.onFinish = onFinish

    // Walk the full text once, recording where each typeable character lands in
    // document (UTF-16) coordinates so non-contiguous "new" regions just work.
    var chars: [Character] = []
    var positions: [Int] = []
    var lengths: [Int] = []
    var offset = replaceRange.location
    let mask = typeableMask
    for (index, character) in fullText.enumerated() {
      let length = String(character).utf16.count
      if index < mask.count, mask[index] {
        chars.append(character)
        positions.append(offset)
        lengths.append(length)
      }
      offset += length
    }
    self.typeChars = chars
    self.typePositions = positions
    self.typeLengths = lengths
    self.trainer = TypingTrainer(target: String(chars))
  }

  func start() {
    guard let textView, let storage = textView.textStorage else { return }
    // Re-grey the suggested text after Highlightr's async coloring lands.
    if let code = storage as? CodeAttributedString {
      codeStorage = code
      ghostReapplier.onDidHighlight = { [weak self] in
        // Highlightr calls back on the main thread once coloring completes.
        MainActor.assumeIsolated { self?.reapplyGhostAfterHighlight() }
      }
      code.highlightDelegate = ghostReapplier
    }
    let range = NSRange(location: baseLocation, length: (originalText as NSString).length)
    if textView.shouldChangeText(in: range, replacementString: fullText) {
      storage.replaceCharacters(in: range, with: fullText)
      textView.didChangeText()
    }
    // Force a layout pass so the document view grows to the full inserted text,
    // otherwise the scroll view thinks there's nothing below the fold to scroll.
    if let container = textView.textContainer {
      textView.layoutManager?.ensureLayout(for: container)
    }
    applyGhost()
    moveCaret()
    textView.window?.makeFirstResponder(textView)
    report()
    if typeChars.isEmpty { complete() }
  }

  /// Handles a keyDown; returns true when consumed.
  func handle(_ event: NSEvent) -> Bool {
    guard isActive else { return false }
    // ⌘I toggles "write your own code" mode (insert text the AI didn't suggest).
    if event.modifierFlags.contains(.command),
       event.charactersIgnoringModifiers?.lowercased() == "i" {
      setFreeMode(!isFreeMode)
      return true
    }
    // Let other app shortcuts (⌘/⌃) through so Save, Undo, etc. still work.
    if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
      return false
    }
    switch event.keyCode {
    case 51, 117: // backspace / forward delete
      if isFreeMode { freeBackspace() } else { backspace() }
      return true
    case 53: // escape — leave free mode if in it, else let the HUD cancel
      if isFreeMode {
        setFreeMode(false)
        return true
      }
      return false
    case 126: scroll(lines: -3); return true  // up arrow → scroll up
    case 125: scroll(lines: 3); return true   // down arrow → scroll down
    case 116: scroll(pages: -1); return true  // page up
    case 121: scroll(pages: 1); return true   // page down
    case 123, 124: // left / right — keep the caret pinned to the trace
      return true
    default:
      break
    }

    let typedChar: Character
    switch event.keyCode {
    case 36, 76: typedChar = "\n" // return / enter
    case 48: typedChar = "\t"     // tab
    default:
      guard let first = event.charactersIgnoringModifiers?.first else { return true }
      typedChar = first
    }
    if isFreeMode {
      freeInsert(typedChar)
    } else {
      advance(typed: typedChar)
    }
    return true
  }

  /// Switches between tracing the AI suggestion and writing your own code.
  private func setFreeMode(_ on: Bool) {
    guard isFreeMode != on else { return }
    isFreeMode = on
    freeRun = []
    report()
  }

  func finishNow() {
    complete()
  }

  func cancel() {
    guard isActive else { return }
    isActive = false
    codeStorage?.highlightDelegate = nil
    clearGhost()
    guard let textView, let storage = textView.textStorage else { return }
    let range = NSRange(location: baseLocation, length: nsFullLength)
    if textView.shouldChangeText(in: range, replacementString: originalText) {
      storage.replaceCharacters(in: range, with: originalText)
      textView.didChangeText()
    }
    textView.setSelectedRange(
      NSRange(location: baseLocation, length: (originalText as NSString).length)
    )
  }

  // MARK: Internals

  /// Number of typeable characters revealed so far.
  private var revealed: Int { typed.count }

  /// The caret's document offset given `count` typeable chars revealed: the
  /// position of the next char to type, or just past the last one (plus any of
  /// the user's own trailing chars) when the trace is done.
  private func caretLocation(forRevealed count: Int) -> Int {
    if count < typePositions.count {
      return typePositions[count]
    }
    if let last = typePositions.indices.last {
      return typePositions[last] + typeLengths[last] + tailFreeLength
    }
    return baseLocation + tailFreeLength
  }

  private func advance(typed char: Character) {
    guard revealed < typeChars.count else { return }
    let index = revealed
    typed.append(char)
    trainer.update(typed: typed)
    revealGhost(at: index)
    moveCaret()
    report()
    if revealed >= typeChars.count {
      complete()
    }
  }

  private func backspace() {
    guard revealed > 0 else { return }
    typed.removeLast()
    trainer.update(typed: typed)
    ghost(at: revealed)
    moveCaret()
    report()
  }

  // MARK: Write-your-own (free mode)

  /// Inserts a character the AI never suggested at the caret, tinted as the
  /// user's own. The AI ghost after the caret shifts right to make room.
  private func freeInsert(_ char: Character) {
    guard let textView, let storage = textView.textStorage else { return }
    let location = caretLocation(forRevealed: revealed)
    let string = String(char)
    let length = (string as NSString).length
    let range = NSRange(location: location, length: 0)
    guard textView.shouldChangeText(in: range, replacementString: string) else { return }
    storage.replaceCharacters(in: range, with: string)
    textView.didChangeText()

    textView.layoutManager?.addTemporaryAttributes(
      [.foregroundColor: ownColor],
      forCharacterRange: NSRange(location: location, length: length)
    )

    // Push the not-yet-typed AI chars (and the running tail) past the insertion.
    if revealed < typePositions.count {
      for index in revealed..<typePositions.count {
        typePositions[index] += length
      }
    } else {
      tailFreeLength += length
    }
    nsFullLength += length
    ownCharacters += 1
    freeRun.append(length)
    moveCaret()
    report()
  }

  /// Deletes the last character from the current free run (never AI text).
  private func freeBackspace() {
    guard let last = freeRun.last,
          let textView, let storage = textView.textStorage else { return }
    let length = last
    let location = caretLocation(forRevealed: revealed) - length
    guard location >= baseLocation else { return }
    let range = NSRange(location: location, length: length)
    guard textView.shouldChangeText(in: range, replacementString: "") else { return }
    storage.replaceCharacters(in: range, with: "")
    textView.didChangeText()

    if revealed < typePositions.count {
      for index in revealed..<typePositions.count {
        typePositions[index] -= length
      }
    } else {
      tailFreeLength -= length
    }
    nsFullLength -= length
    ownCharacters -= 1
    freeRun.removeLast()
    moveCaret()
    report()
  }

  private func moveCaret() {
    let caret = NSRange(location: caretLocation(forRevealed: revealed), length: 0)
    textView?.setSelectedRange(caret)
    textView?.scrollRangeToVisible(caret)
  }

  /// Greys every not-yet-typed character (called once at start).
  private func applyGhost() {
    greyUntyped()
  }

  /// Re-greys the not-yet-typed characters after Highlightr finishes a
  /// (re)highlight — its async coloring would otherwise paint over the grey and
  /// make the suggested text look syntax-colored. Characters that are unchanged
  /// context or already typed keep their real syntax colors (we never touch
  /// them), so the file stays properly highlighted around the trace.
  private func reapplyGhostAfterHighlight() {
    guard isActive else { return }
    greyUntyped()
  }

  private func greyUntyped() {
    guard revealed < typePositions.count else { return }
    for index in revealed..<typePositions.count {
      ghost(at: index)
    }
  }

  /// Greys the typeable character at `index` (still to be typed).
  private func ghost(at index: Int) {
    guard let layoutManager = textView?.layoutManager,
          typePositions.indices.contains(index) else { return }
    layoutManager.addTemporaryAttributes(
      [.foregroundColor: ghostColor],
      forCharacterRange: NSRange(location: typePositions[index], length: typeLengths[index])
    )
  }

  /// Removes the grey from the typeable character at `index` now that it's been
  /// typed, revealing its real syntax color.
  private func revealGhost(at index: Int) {
    guard let layoutManager = textView?.layoutManager,
          typePositions.indices.contains(index) else { return }
    layoutManager.removeTemporaryAttribute(
      .foregroundColor,
      forCharacterRange: NSRange(location: typePositions[index], length: typeLengths[index])
    )
  }

  private func clearGhost() {
    guard let layoutManager = textView?.layoutManager else { return }
    layoutManager.removeTemporaryAttribute(
      .foregroundColor,
      forCharacterRange: NSRange(location: baseLocation, length: nsFullLength)
    )
  }

  private func complete() {
    guard isActive else { return }
    isActive = false
    codeStorage?.highlightDelegate = nil
    trainer.finish()
    clearGhost()
    textView?.setSelectedRange(NSRange(location: baseLocation + nsFullLength, length: 0))
    let elapsed = trainer.elapsed()
    onFinish(
      TypingSession(
        date: Date(),
        wpm: trainer.wpm(),
        accuracy: trainer.accuracy,
        characters: trainer.correctCount,
        durationMs: Int(elapsed * 1000)
      )
    )
  }

  private func report() {
    onChange(
      Progress(
        wpm: trainer.wpm(),
        accuracy: trainer.accuracy,
        progress: trainer.progress,
        reachedEnd: trainer.reachedEnd,
        isFreeMode: isFreeMode,
        ownCharacters: ownCharacters
      )
    )
  }

  // MARK: Scrolling (the caret is pinned, so arrows/page keys scroll instead)

  private func scroll(lines: Int) {
    let lineHeight = ((textView?.font?.pointSize ?? 13) * 1.5)
    scrollBy(dy: CGFloat(lines) * lineHeight)
  }

  private func scroll(pages: Int) {
    guard let scrollView = textView?.enclosingScrollView else { return }
    let pageHeight = scrollView.contentView.bounds.height * 0.9
    scrollBy(dy: CGFloat(pages) * pageHeight)
  }

  private func scrollBy(dy: CGFloat) {
    guard let scrollView = textView?.enclosingScrollView else { return }
    let clip = scrollView.contentView
    let maxY = max(0, (scrollView.documentView?.bounds.height ?? 0) - clip.bounds.height)
    var origin = clip.bounds.origin
    origin.y = min(max(0, origin.y + dy), maxY)
    clip.scroll(to: origin)
    scrollView.reflectScrolledClipView(clip)
  }
}

/// Bridges Highlightr's `HighlightDelegate` (an `@objc` protocol) to a Swift
/// closure so the typing session can re-apply its grey ghost after each async
/// highlight pass.
final class GhostReapplier: NSObject, HighlightDelegate {
  var onDidHighlight: (() -> Void)?

  func didHighlight(_ range: NSRange, success: Bool) {
    onDidHighlight?()
  }
}

/// The single focused code editor. Backed by Highlightr's `CodeAttributedString`
/// so syntax highlighting is real (highlight.js), not a regex guess.
struct FocusEditorView: NSViewRepresentable {
  @Binding var text: String
  var isEditable: Bool
  var language: CodeLanguage
  var bridge: EditorBridge
  var onTriggerAI: () -> Void

  /// A dark highlight.js theme that reads well on the app's graphite editor.
  private static let themeName = "atom-one-dark"
  private static let editorFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text, language: language)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let scrollView = NSScrollView()
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false

    let storage = CodeAttributedString()
    storage.highlightr.setTheme(to: Self.themeName)
    storage.highlightr.theme.codeFont = Self.editorFont
    storage.language = language.highlightrName

    let layoutManager = NSLayoutManager()
    storage.addLayoutManager(layoutManager)
    let container = NSTextContainer(
      containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    )
    container.widthTracksTextView = true
    layoutManager.addTextContainer(container)

    let textView = FocusTextView(frame: .zero, textContainer: container)
    textView.delegate = context.coordinator
    textView.onCommandReturn = onTriggerAI
    textView.isRichText = false
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    textView.allowsUndo = true
    textView.font = Self.editorFont
    textView.insertionPointColor = NSColor(srgbHex: 0x8098FF)
    textView.backgroundColor = .clear
    textView.drawsBackground = false
    textView.isEditable = isEditable
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    // Without an unbounded maxSize the text view is capped at its initial frame
    // height, so long files never lay out past the fold and the scroll view
    // rubber-bands back to the top. Let it grow vertically to fit the content.
    textView.minSize = NSSize(width: 0, height: 0)
    textView.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude,
      height: CGFloat.greatestFiniteMagnitude
    )
    textView.textContainerInset = NSSize(width: 12, height: 12)
    textView.autoresizingMask = [.width]
    textView.string = text

    scrollView.documentView = textView
    bridge.textView = textView
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    guard let textView = scrollView.documentView as? FocusTextView else {
      return
    }
    context.coordinator.text = $text
    context.coordinator.language = language
    textView.onCommandReturn = onTriggerAI
    textView.isEditable = isEditable
    bridge.textView = textView

    if let storage = textView.textStorage as? CodeAttributedString,
       storage.language != language.highlightrName {
      storage.language = language.highlightrName
    }

    // Only overwrite when the file actually changed underneath us — avoids
    // clobbering the cursor on every keystroke.
    if textView.string != text {
      let selected = textView.selectedRange()
      textView.string = text
      let clamped = NSRange(
        location: min(selected.location, (text as NSString).length),
        length: 0
      )
      textView.setSelectedRange(clamped)
    }
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>
    var language: CodeLanguage

    init(text: Binding<String>, language: CodeLanguage) {
      self.text = text
      self.language = language
    }

    func textDidChange(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else {
        return
      }
      text.wrappedValue = textView.string
    }
  }
}
