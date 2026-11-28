import SwiftUI

extension View {
  func buttonPointer() -> some View { modifier(ButtonPointer()) }
}

private struct ButtonPointer: ViewModifier {
  @Environment(\.isEnabled) private var enabled

  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 15, *) {
      content.pointerStyle(enabled ? .link : nil)
    } else {
      content.background {
        if enabled { HandCursorArea().accessibilityHidden(true) }
      }
    }
  }
}

private struct HandCursorArea: NSViewRepresentable {
  final class CursorView: NSView {
    override func resetCursorRects() {
      super.resetCursorRects()
      addCursorRect(visibleRect, cursor: .pointingHand)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }

  func makeNSView(context: Context) -> CursorView { CursorView() }
  func updateNSView(_ view: CursorView, context: Context) {}
}
