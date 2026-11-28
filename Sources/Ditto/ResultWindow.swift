import AppKit

@MainActor final class ResultWindow: NSPanel {
  private let scrollView = NSTextView.scrollableTextView()

  init() {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 180),
      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: true)
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    contentMinSize = NSSize(width: 240, height: 90)
    titlebarSeparatorStyle = .none
    let text = scrollView.documentView as! NSTextView
    text.isEditable = false
    text.isSelectable = true
    text.font = .systemFont(ofSize: 15)
    text.textContainerInset = NSSize(width: 14, height: 10)
    scrollView.autohidesScrollers = true
    contentView = scrollView
  }

  func show(_ result: String, title: String, near anchor: NSPoint?) {
    self.title = title
    let text = scrollView.documentView as! NSTextView
    text.string = result
    text.setSelectedRange(NSRange(location: 0, length: 0))
    text.scrollToBeginningOfDocument(nil)
    if !isVisible {
      if let anchor, let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) {
        setFrameTopLeftPoint(NSPoint(x: anchor.x, y: anchor.y - 8))
        setFrame(constrainFrameRect(frame, to: screen), display: false)
      } else {
        center()
      }
    }
    makeKeyAndOrderFront(nil)
  }

  override func cancelOperation(_ sender: Any?) { performClose(sender) }
}
