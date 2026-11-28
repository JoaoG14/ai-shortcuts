import AppKit
import ApplicationServices

struct Selection {
  let element: AXUIElement
  let pid: pid_t
  let window: AXUIElement?
  let text: String
  let range: CFRange?
  let anchor: NSPoint

  static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  private static func windowElement(_ item: AXUIElement, attribute key: String) -> AXUIElement? {
    guard let value = attribute(item, key), CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  var isSourceWindowFocused: Bool {
    guard let window else { return true }
    guard let focused = Self.windowElement(AXUIElementCreateApplication(pid),
      attribute: kAXFocusedWindowAttribute) else { return false }
    return CFEqual(window, focused)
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
    let item = focus as! AXUIElement
    guard attribute(item, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
      let text = attribute(item, kAXSelectedTextAttribute) as? String, !text.isEmpty
    else {
      throw DittoError("Select some text in an accessible text field first.")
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
    let focusedWindow = windowElement(AXUIElementCreateApplication(app.processIdentifier),
      attribute: kAXFocusedWindowAttribute)
    return Self(element: item, pid: app.processIdentifier, window: focusedWindow, text: text, range: range, anchor: anchor)
  }
  func replace(with result: String) throws {
    guard let current = try? Self.capture(), pid == current.pid, CFEqual(element, current.element),
      text == current.text,
      let range, let now = current.range, range.location == now.location, range.length == now.length
    else {
      throw DittoError("The original selection is no longer available.")
    }
    guard
      AXUIElementSetAttributeValue(
        element, kAXSelectedTextAttribute as CFString, result as CFString) == .success
    else {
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
