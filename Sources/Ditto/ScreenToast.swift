import SwiftUI

@MainActor final class ScreenToast {
  private var panel: NSPanel?
  private var timeout: Task<Void, Never>?

  private var isError = false

  var hasVisibleError: Bool { isError && panel?.isVisible == true }

  func show(_ message: ToastMessage, on screen: NSScreen, actionTitle: String? = nil, action: (() -> Void)? = nil) {
    dismiss()
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    panel.isReleasedWhenClosed = false
    panel.level = .statusBar
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.ignoresMouseEvents = actionTitle == nil

    let visible = screen.visibleFrame
    let font = NSFont.systemFont(ofSize: 16, weight: .semibold)
    let textWidth = (message.text as NSString).size(withAttributes: [.font: font]).width
    let width = min(max(textWidth + (actionTitle == nil ? 72 : 240), 190), 560, visible.width - 32)
    let host = NSHostingController(rootView:
      HStack(spacing: 14) {
        ToastLabel(message: message, fontSize: 16)
        if let actionTitle, let action {
          Button(actionTitle, action: action).buttonPointer()
          Button(action: dismiss) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
          }
          .buttonStyle(.plain).buttonPointer().accessibilityLabel("Dismiss")
        }
      }
      .padding(.horizontal, 20).padding(.vertical, 13)
      .frame(width: width)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
    )
    let height = host.sizeThatFits(in: NSSize(width: width, height: 600)).height
    panel.contentViewController = host
    panel.setFrame(NSRect(x: visible.midX - width / 2, y: visible.maxY - height - 12,
      width: width, height: height), display: true)
    isError = message.isError
    self.panel = panel
    panel.orderFrontRegardless()
    AccessibilityNotification.Announcement(message.text).post()
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(actionTitle != nil ? 12 : message.isError ? 6 : 3)) } catch { return }
      self?.dismiss()
    }
  }

  func dismiss() {
    timeout?.cancel()
    timeout = nil
    panel?.orderOut(nil)
    panel = nil
  }
}
