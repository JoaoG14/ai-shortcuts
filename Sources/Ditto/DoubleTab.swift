import AppKit

/// Buffers only the first plain Tab in an eligible editor. An intervening event must reach
/// the app after the buffered Tab, even when both arrive before the timeout.
@MainActor final class DoubleTab {
  private var first: (action: TextAction, target: Selection?, pid: pid_t, down: CGEvent, time: TimeInterval)?
  private var up: CGEvent?
  private var timer: Timer?

  func handle(_ event: NSEvent, proxy: CGEventTapProxy, enabled: Bool,
    capture: (NSRunningApplication) -> (TextAction, Selection?)?,
    perform: (TextAction, Selection?) -> Void) -> Bool {
    let plainTab = event.type != .flagsChanged && event.keyCode == BindingKey.doubleTab.code
      && event.modifierFlags.intersection(BindingKey.mask).isEmpty
    if let first {
      if plainTab, event.type == .keyUp {
        up = event.cgEvent?.copy()
        return true
      }
      if enabled, plainTab, event.type == .keyDown, !event.isARepeat, up != nil,
        event.timestamp - first.time <= BindingKey.doubleTapInterval,
        NSWorkspace.shared.frontmostApplication?.processIdentifier == first.pid,
        first.target?.shortcutTargetStillCurrent != false {
        reset()
        perform(first.action, first.target)
        return true
      }
      flush(proxy: proxy)
      if plainTab { return false }
    }
    guard enabled, plainTab, event.type == .keyDown, !event.isARepeat,
      let app = NSWorkspace.shared.frontmostApplication, let (action, target) = capture(app),
      let down = event.cgEvent?.copy() else { return false }
    first = (action, target, app.processIdentifier, down, event.timestamp)
    let deadline = Timer(timeInterval: BindingKey.doubleTapInterval, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.flush(proxy: nil) }
    }
    timer = deadline
    RunLoop.main.add(deadline, forMode: .common)
    return true
  }

  private func flush(proxy: CGEventTapProxy?) {
    guard let first else { return }
    let release = up
    reset()
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == first.pid else { return }
    for event in [first.down, release].compactMap({ $0 }) {
      if let proxy { event.tapPostEvent(proxy) }
      else { event.post(tap: .cgAnnotatedSessionEventTap) }
    }
  }

  private func reset() {
    timer?.invalidate()
    timer = nil
    first = nil
    up = nil
  }
}
