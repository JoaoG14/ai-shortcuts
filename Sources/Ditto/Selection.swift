import AppKit
import ApplicationServices

struct Selection {
  let element: AXUIElement
  let pid: pid_t
  let window: AXUIElement?
  let text: String
  let canReplace: Bool
  let range: CFRange?
  let anchor: NSPoint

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

  static func capture() throws -> Self {
    guard AXIsProcessTrusted() else {
      throw DittoError("Allow AI Shortcuts in System Settings → Privacy & Security → Accessibility.")
    }
    guard let app = NSWorkspace.shared.frontmostApplication,
      let focus = attribute(
        AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
      CFGetTypeID(focus) == AXUIElementGetTypeID()
    else { throw DittoError("Select text in another app first.") }
    let focused = focus as! AXUIElement
    guard attribute(focused, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
      let (item, text) = selectedText(in: focused)
    else {
      throw DittoError("Select some text in the document or field first.")
    }
    var range: CFRange?
    var anchor = NSEvent.mouseLocation
    if let raw = attribute(item, kAXSelectedTextRangeAttribute),
      CFGetTypeID(raw) == AXValueGetTypeID()
    {
      var r = CFRange()
      if AXValueGetValue(raw as! AXValue, .cfRange, &r) { range = r }
      var bounds: CFTypeRef?
      if AXUIElementCopyParameterizedAttributeValue(
        item, kAXBoundsForRangeParameterizedAttribute as CFString, raw, &bounds) == .success,
        let bounds, CFGetTypeID(bounds) == AXValueGetTypeID()
      {
        var rect = CGRect.zero
        if AXValueGetValue(bounds as! AXValue, .cgRect, &rect), !rect.isEmpty,
          let primary = NSScreen.screens.first
        {
          anchor = NSPoint(x: rect.minX, y: primary.frame.maxY - rect.minY)
        }
      }
    }
    let focusedWindow = elementAttribute(AXUIElementCreateApplication(app.processIdentifier),
      attribute: kAXFocusedWindowAttribute)
    var writable = DarwinBoolean(false)
    let canReplace = range != nil && AXUIElementIsAttributeSettable(item,
      kAXSelectedTextAttribute as CFString, &writable) == .success && writable.boolValue
    return Self(element: item, pid: app.processIdentifier, window: focusedWindow, text: text,
      canReplace: canReplace, range: range, anchor: anchor)
  }
  func replaceIfEditable(with result: String) async throws -> Bool {
    guard canReplace else { return false }
    guard let current = try? Self.capture(), pid == current.pid, CFEqual(element, current.element),
      text == current.text,
      let range, let now = current.range, range.location == now.location, range.length == now.length
    else {
      throw DittoError("The original selection is no longer available.")
    }
    guard current.canReplace else { return false }
    switch AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, result as CFString) {
    case .success:
      // Some web views accept the write but leave the original selection untouched.
      guard result != text, Self.attribute(element, kAXSelectedTextAttribute) as? String == text
      else { return true }
      try await Task.sleep(for: .milliseconds(100))
      return Self.attribute(element, kAXSelectedTextAttribute) as? String != text
    case .attributeUnsupported, .notImplemented: return false
    default:
      throw DittoError("This app couldn’t replace the selected text.")
    }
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
