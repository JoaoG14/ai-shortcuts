import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct Selection {
  let element: AXUIElement
  let pid: pid_t
  let window: AXUIElement?
  let text: String
  let canReplace: Bool
  let range: CFRange?
  private let markerRange: CFTypeRef?

  static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  private static func elementAttribute(_ item: AXUIElement, attribute key: String) -> AXUIElement? {
    guard let value = attribute(item, key), CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  var isSourceWindowFocused: Bool {
    guard let window else { return true }
    guard let focused = Self.elementAttribute(AXUIElementCreateApplication(pid),
      attribute: kAXFocusedWindowAttribute) else { return false }
    return CFEqual(window, focused)
  }

  private static func selectedText(in focus: AXUIElement) -> (AXUIElement, String)? {
    if let text = attribute(focus, kAXSelectedTextAttribute) as? String, !text.isEmpty {
      return (focus, text)
    }
    // WebKit exposes document selections as text markers on the enclosing web area.
    var ancestor: AXUIElement? = focus
    for _ in 0..<32 {
      guard let element = ancestor else { break }
      let role = attribute(element, kAXRoleAttribute) as? String
      if role == "AXWebArea" {
        if let text = attribute(element, kAXSelectedTextAttribute) as? String, !text.isEmpty {
          return (element, text)
        }
        var value: CFTypeRef?
        guard let marker = attribute(element, "AXSelectedTextMarkerRange"),
          AXUIElementCopyParameterizedAttributeValue(element, "AXStringForTextMarkerRange" as CFString,
            marker, &value) == .success, let text = value as? String, !text.isEmpty else { return nil }
        return (element, text)
      }
      if role == kAXWindowRole || role == kAXApplicationRole { break }
      ancestor = elementAttribute(element, attribute: kAXParentAttribute)
    }
    return nil
  }

  @MainActor static func capture(from app: NSRunningApplication) async throws -> Self {
    guard AXIsProcessTrusted() else {
      throw DittoError("Allow AI Shortcuts in System Settings → Privacy & Security → Accessibility.")
    }
    let pid = app.processIdentifier
    let application = AXUIElementCreateApplication(pid)
    // Electron loads character positions asynchronously when an accessibility client requests them.
    if attribute(application, "AXManualAccessibility") as? Bool == false {
      AXUIElementSetAttributeValue(application, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
    let focus = elementAttribute(application, attribute: kAXFocusedUIElementAttribute)
    guard !IsSecureEventInputEnabled(),
      focus.flatMap({ attribute($0, kAXSubroleAttribute) as? String }) != kAXSecureTextFieldSubrole
    else { throw DittoError("Select text outside the password field.") }
    if let focus, let selection = accessibilitySelection(in: focus, pid: pid) { return selection }

    let window = elementAttribute(application, attribute: kAXFocusedWindowAttribute)
    let text = try await copySelectedText(from: app)
    return Self(element: focus ?? application, pid: pid, window: window, text: text,
      canReplace: false, range: nil, markerRange: nil)
  }

  // Some browsers and canvas editors only expose their selection through Copy.
  @MainActor private static var copying = false
  @MainActor private static func copySelectedText(from app: NSRunningApplication) async throws -> String {
    while copying { try await Task.sleep(for: .milliseconds(20)) }
    try Task.checkCancellation()
    guard app.isActive, !IsSecureEventInputEnabled() else { throw DittoError("Select text and try again.") }
    copying = true
    defer { copying = false }
    let board = NSPasteboard.general
    let original = board.changeCount
    let previous = try snapshot(of: board)
    guard board.changeCount == original, app.isActive,
      let down = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: false)
    else { throw DittoError("Select text and try again.") }
    for event in [down, up] {
      event.flags = .maskCommand
      event.postToPid(app.processIdentifier)
    }
    // Finish restoring the clipboard even when another shortcut cancels this request.
    for _ in 0..<40 {
      await withCheckedContinuation { continuation in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { continuation.resume() }
      }
      let change = board.changeCount
      guard change != original else { continue }
      guard app.isActive else { break }
      if let owner = board.string(forType: .init("org.nspasteboard.source")),
        owner != app.bundleIdentifier { break }
      let text = board.string(forType: .string)
      guard board.changeCount == change else { break }
      board.clearContents()
      if !previous.isEmpty { board.writeObjects(previous) }
      if let text, !text.isEmpty { return text }
      break
    }
    throw DittoError("This app didn’t copy any selected text.")
  }

  private static func snapshot(of board: NSPasteboard) throws -> [NSPasteboardItem] {
    try (board.pasteboardItems ?? []).map { item in
      let snapshot = NSPasteboardItem()
      for type in item.types {
        guard let data = item.data(forType: type), snapshot.setData(data, forType: type) else {
          throw DittoError("Couldn’t preserve the clipboard.")
        }
      }
      return snapshot
    }
  }

  private static func accessibilitySelection(in focus: AXUIElement, pid: pid_t) -> Self? {
    guard let (item, text) = selectedText(in: focus) else { return nil }
    var range: CFRange?
    if let raw = attribute(item, kAXSelectedTextRangeAttribute),
      CFGetTypeID(raw) == AXValueGetTypeID()
    {
      var r = CFRange()
      if AXValueGetValue(raw as! AXValue, .cfRange, &r) { range = r }
    }
    let focusedWindow = elementAttribute(AXUIElementCreateApplication(pid),
      attribute: kAXFocusedWindowAttribute)
    var writable = DarwinBoolean(false)
    let canReplace = range != nil && AXUIElementIsAttributeSettable(item,
      kAXSelectedTextAttribute as CFString, &writable) == .success && writable.boolValue
    return Self(element: item, pid: pid, window: focusedWindow, text: text,
      canReplace: canReplace, range: range, markerRange: attribute(item, "AXSelectedTextMarkerRange"))
  }

  // Resolve the original range in the editor's current layout, including after a scroll.
  var screenBounds: NSRect? {
    if let markerRange, let rect = bounds(for: markerRange, using: "AXBoundsForTextMarkerRange") {
      return rect
    }
    if var range, let value = AXValueCreate(.cfRange, &range),
      let rect = bounds(for: value, using: kAXBoundsForRangeParameterizedAttribute) {
      return rect
    }
    // While the editor loads character positions, the text run can already have a frame.
    if let markerRange, CFGetTypeID(markerRange) == AXTextMarkerRangeGetTypeID() {
      let start = AXTextMarkerRangeCopyStartMarker(markerRange as! AXTextMarkerRange)
      var run: CFTypeRef?
      if AXUIElementCopyParameterizedAttributeValue(element, "AXUIElementForTextMarker" as CFString,
        start, &run) == .success, let run, CFGetTypeID(run) == AXUIElementGetTypeID(),
        let rect = Self.screenRect(Self.attribute(run as! AXUIElement, "AXFrame")) {
        return rect
      }
    }
    return Self.screenRect(Self.attribute(element, "AXFrame"))
  }

  private func bounds(for range: CFTypeRef, using key: String) -> NSRect? {
    var value: CFTypeRef?
    guard AXUIElementCopyParameterizedAttributeValue(element, key as CFString, range, &value) == .success
    else { return nil }
    return Self.screenRect(value)
  }

  private static func screenRect(_ value: CFTypeRef?) -> NSRect? {
    var rect = CGRect.zero
    guard let value, CFGetTypeID(value) == AXValueGetTypeID(),
      AXValueGetValue(value as! AXValue, .cgRect, &rect), !rect.isEmpty, !rect.isInfinite,
      let primary = NSScreen.screens.first else { return nil }
    rect.origin.y = primary.frame.maxY - rect.maxY
    return rect
  }

  private func stillEditable() throws -> Bool {
    guard !IsSecureEventInputEnabled(), isSourceWindowFocused,
      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let focus = Self.elementAttribute(AXUIElementCreateApplication(pid), attribute: kAXFocusedUIElementAttribute),
      let current = Self.accessibilitySelection(in: focus, pid: pid), CFEqual(element, current.element),
      text == current.text,
      let range, let now = current.range, range.location == now.location, range.length == now.length
    else {
      throw DittoError("The original selection is no longer available.")
    }
    return current.canReplace
  }

  @MainActor func replaceIfEditable(with result: String) async throws -> Bool {
    guard canReplace, try stillEditable() else { return false }
    switch AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, result as CFString) {
    case .success:
      // Some web views accept the write but leave the original selection untouched.
      guard result != text, Self.attribute(element, kAXSelectedTextAttribute) as? String == text
      else { return true }
      try await Task.sleep(for: .milliseconds(100))
      if Self.attribute(element, kAXSelectedTextAttribute) as? String != text { return true }
    case .attributeUnsupported, .notImplemented: break
    default:
      throw DittoError("This app couldn’t replace the selected text.")
    }
    return try await pasteIfEditable(result)
  }

  @MainActor private func pasteIfEditable(_ result: String) async throws -> Bool {
    // A Chromium composer can expose a writable selection while applying edits only through Paste.
    guard let role = Self.attribute(element, kAXRoleAttribute) as? String,
      [kAXTextAreaRole, kAXTextFieldRole].contains(role),
      let value = Self.attribute(element, kAXValueAttribute) as? String, let range,
      let selected = Range(NSRange(location: range.location, length: range.length), in: value),
      value[selected] == text,
      let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
    else { return false }
    let expected = value.replacingCharacters(in: selected, with: result)
    let board = NSPasteboard.general
    let original = board.changeCount
    let previous = try Self.snapshot(of: board)
    try Task.checkCancellation()
    guard try stillEditable(), board.changeCount == original else { return false }
    var ownedChange = board.clearContents()
    defer {
      if board.changeCount == ownedChange {
        board.clearContents()
        if !previous.isEmpty { board.writeObjects(previous) }
      }
    }
    guard board.setString(result, forType: .string) else { throw DittoError("Couldn’t paste the result.") }
    ownedChange = board.changeCount
    for event in [down, up] {
      event.flags = .maskCommand
      event.postToPid(pid)
    }
    for _ in 0..<40 {
      try await Task.sleep(for: .milliseconds(20))
      if Self.attribute(element, kAXValueAttribute) as? String == expected { return true }
      if board.changeCount != ownedChange { throw DittoError("The clipboard changed before the paste finished.") }
    }
    return false
  }
}

final class KeyListener {
  var handle: (NSEvent) -> Bool = { _ in false }
  private var tap: CFMachPort?
  var isListening: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
  func start() {
    guard AXIsProcessTrusted() else { return }
    if let tap {
      if !isListening { CGEvent.tapEnable(tap: tap, enable: true) }
      return
    }
    let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(UInt64(0)) {
      $0 | (1 << $1.rawValue)
    }
    tap = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
      eventsOfInterest: mask,
      callback: { _, type, cg, context in
        guard let context else { return Unmanaged.passUnretained(cg) }
        let listener = Unmanaged<KeyListener>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
          if let tap = listener.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if let event = NSEvent(cgEvent: cg), listener.handle(event) {
          return nil
        }
        return Unmanaged.passUnretained(cg)
      }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    if let tap {
      CFRunLoopAddSource(
        CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
      CGEvent.tapEnable(tap: tap, enable: true)
    }
  }
}
