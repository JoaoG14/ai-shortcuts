import AppKit

enum MenuBarActivity {
  case idle, working(String), done(String), failed(String)
}

private final class MenuBarSpinner: NSProgressIndicator {
  // Keep the status menu clickable while a request is running.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor final class MenuBarIndicator {
  private let button: NSStatusBarButton
  private let idleIcon: NSImage? = {
    let url = Bundle.module.url(forResource: "ControlKey", withExtension: "svg", subdirectory: "Marks")
    let image = url.flatMap(NSImage.init(contentsOf:))
    image?.isTemplate = true
    return image
  }()
  private let spinner = MenuBarSpinner()
  private let completionSound = NSSound(named: "Tink")
  private var reset: Task<Void, Never>?

  init(button: NSStatusBarButton) {
    self.button = button
    completionSound?.volume = 0.4
    spinner.style = .spinning
    spinner.controlSize = .small
    spinner.isDisplayedWhenStopped = false
    spinner.setAccessibilityElement(false)
    spinner.translatesAutoresizingMaskIntoConstraints = false
    button.addSubview(spinner)
    NSLayoutConstraint.activate([
      spinner.centerXAnchor.constraint(equalTo: button.centerXAnchor),
      spinner.centerYAnchor.constraint(equalTo: button.centerYAnchor),
      spinner.widthAnchor.constraint(equalToConstant: 14),
      spinner.heightAnchor.constraint(equalToConstant: 14),
    ])
    show(.idle)
  }

  func show(_ activity: MenuBarActivity) {
    reset?.cancel()
    reset = nil
    spinner.stopAnimation(nil)
    let image: NSImage?
    let label: String
    switch activity {
    case .idle:
      image = idleIcon
      label = "AI Shortcuts"
    case .working(let name):
      label = "AI Shortcuts is running \(name)"
      if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: nil)
      } else {
        image = nil
        spinner.startAnimation(nil)
      }
    case .done(let message):
      completionSound?.play()
      image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
      label = "AI Shortcuts: \(message)"
    case .failed(let message):
      image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
      label = "AI Shortcuts: \(message)"
    }
    button.image = image
    button.toolTip = label
    button.setAccessibilityLabel(label)
    switch activity {
    case .done, .failed:
      reset = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        self?.show(.idle)
      }
    case .idle, .working: break
    }
  }
}
