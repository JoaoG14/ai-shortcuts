import AppKit

/// Window Server IDs distinguish documents even when two windows have the same frame.
struct SourceWindow {
  let number: Int
  let frame: NSRect

  static func frontmost(in pid: pid_t) -> Self? {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
        as? [[String: Any]], let screen = NSScreen.screens.first
    else { return nil }

    // The list is front to back. Skip menus, tooltips and other auxiliary surfaces.
    for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == pid
      && window[kCGWindowLayer as String] as? Int == 0 {
      guard let number = window[kCGWindowNumber as String] as? Int,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        var rect = CGRect(dictionaryRepresentation: bounds), !rect.isEmpty
      else { continue }
      rect.origin.y = screen.frame.maxY - rect.maxY
      return Self(number: number, frame: rect)
    }
    return nil
  }

  var exists: Bool {
    let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [Any]
    return info?.isEmpty == false
  }

  static func panelFrame(size: NSSize, selection: NSRect?, current: NSRect, visible: NSRect) -> NSRect? {
    let area = current.intersection(visible)
    guard !area.isEmpty else { return nil }
    let width = min(size.width, area.width)
    let height = min(size.height, area.height)
    let dx = min(6, (area.width - width) / 2)
    let dy = min(6, (area.height - height) / 2)
    let x = (selection?.midX ?? area.midX) - width / 2
    var y = area.midY - height / 2
    if let selection {
      let above = selection.maxY + 8
      let below = selection.minY - 8 - height
      y = above + height <= area.maxY - dy || below < area.minY + dy ? above : below
    }
    return NSRect(x: min(max(x, area.minX + dx), area.maxX - width - dx),
      y: min(max(y, area.minY + dy), area.maxY - height - dy), width: width, height: height)
  }
}
