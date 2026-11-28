import SwiftUI

/// Place inside the scroll content so only this list's scrollbar is styled.
struct MinimalScrollbar: NSViewRepresentable {
  final class Anchor: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window != nil, let scroll = enclosingScrollView,
        !(scroll.verticalScroller is Thumb) else { return }
      scroll.verticalScroller = Thumb()
      scroll.autohidesScrollers = true
    }
  }

  func makeNSView(context: Context) -> Anchor { Anchor() }
  func updateNSView(_ view: Anchor, context: Context) {}
}

private final class Thumb: NSScroller {
  override class var isCompatibleWithOverlayScrollers: Bool { true }

  override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

  override func drawKnob() {
    let knob = rect(for: .knob)
    guard knob.height > 4 else { return }
    let rect = NSRect(x: knob.midX - 2, y: knob.minY + 2, width: 4, height: knob.height - 4)
    let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    NSColor.labelColor.withAlphaComponent(highContrast ? 0.65 : 0.26).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
  }
}
