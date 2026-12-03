import SwiftUI

extension View {
  /// Pointing hand on hover; a closed hand while `grabbing` (a row being dragged).
  func buttonPointer(grabbing: Bool = false) -> some View {
    modifier(ButtonPointer(grabbing: grabbing))
  }
}

private struct ButtonPointer: ViewModifier {
  @Environment(\.isEnabled) private var enabled
  var grabbing: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 15, *) {
      content.pointerStyle(grabbing ? .grabActive : enabled ? .link : nil)
    } else {
      content.background {
        if enabled || grabbing {
          CursorArea(cursor: grabbing ? .closedHand : .pointingHand).accessibilityHidden(true)
        }
      }
    }
  }
}

private struct CursorArea: NSViewRepresentable {
  final class CursorView: NSView {
    var cursor = NSCursor.pointingHand {
      didSet { if cursor != oldValue { window?.invalidateCursorRects(for: self) } }
    }

    override func resetCursorRects() {
      super.resetCursorRects()
      addCursorRect(visibleRect, cursor: cursor)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }

  var cursor: NSCursor

  func makeNSView(context: Context) -> CursorView {
    let view = CursorView()
    view.cursor = cursor
    return view
  }

  func updateNSView(_ view: CursorView, context: Context) { view.cursor = cursor }
}
