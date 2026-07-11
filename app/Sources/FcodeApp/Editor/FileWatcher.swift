import CoreServices
import Foundation

/// Watches a directory tree with FSEvents and fires `onChange` (debounced by the
/// stream latency) whenever anything under it is created, removed, or renamed —
/// so the file browser and index stay live without polling. This is what makes
/// `create-next-app` (and edits from other tools) show up immediately.
final class FileWatcher {
  private var stream: FSEventStreamRef?
  private let onChange: () -> Void
  private let queue = DispatchQueue(label: "app.fcode.filewatcher")

  init(onChange: @escaping () -> Void) {
    self.onChange = onChange
  }

  func start(path: String) {
    stop()

    var context = FSEventStreamContext(
      version: 0,
      info: Unmanaged.passUnretained(self).toOpaque(),
      retain: nil,
      release: nil,
      copyDescription: nil
    )

    // No captures → converts to a C function pointer. We pull `self` back out of
    // the context's info pointer and just fire the change callback.
    let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
      guard let info else { return }
      Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
    }

    guard let stream = FSEventStreamCreate(
      kCFAllocatorDefault,
      callback,
      &context,
      [path] as CFArray,
      FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
      0.4,
      FSEventStreamCreateFlags(
        kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
      )
    ) else {
      return
    }

    self.stream = stream
    FSEventStreamSetDispatchQueue(stream, queue)
    FSEventStreamStart(stream)
  }

  func stop() {
    guard let stream else { return }
    FSEventStreamStop(stream)
    FSEventStreamInvalidate(stream)
    FSEventStreamRelease(stream)
    self.stream = nil
  }

  deinit { stop() }
}
