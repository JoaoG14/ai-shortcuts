import SwiftUI

@main
enum DittoApp {
  @MainActor static func main() {
    let app = NSApplication.shared
    let delegate = AppController()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
}

private final class DittoWindow: NSWindow {
  override func update() {
    super.update()
    guard !styleMask.contains(.fullScreen) else { return }
    let buttons: [ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    for (index, type) in buttons.enumerated() {
      guard let button = standardWindowButton(type), let bar = button.superview else { continue }
      let center = NSPoint(x: 31 + CGFloat(index) * 22, y: frame.height - 29.5)
      let point = bar.convert(center, from: nil)
      // AppKit draws a 12-point light inside its 14-point button.
      let rect = NSRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)
      if button.frame != rect {
        button.frame = rect
        button.setBoundsSize(NSSize(width: 14, height: 14))
      }
    }
  }
}

extension NSRect {
  /// This frame shrunk to fit `visible`, never below `minimum`, and centered there. Nil when it already fits.
  func fitted(in visible: NSRect, minimum: NSSize) -> NSRect? {
    let size = NSSize(width: max(min(width, visible.width), minimum.width),
      height: max(min(height, visible.height), minimum.height))
    guard size != self.size else { return nil }
    return NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
      width: size.width, height: size.height)
  }
}

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
  let settings = Settings()
  private let computerUse = ComputerUseSetup()
  private lazy var stopItem = NSMenuItem(title: "Stop Computer use", action: #selector(stopComputerUse), keyEquivalent: "")
  private let listener = KeyListener()
  private var taps = ControlTaps()
  private let doubleTab = DoubleTab()
  private var awaitingInsertion = false
  private var swallowed: Set<UInt16> = []
  private var window: NSWindow!
  private var item: NSStatusItem!
  private(set) var indicator: MenuBarIndicator?
  private var panel: NSPanel?
  private let shortcutToast = ScreenToast()
  private lazy var recoveryItem = NSMenuItem(title: "", action: #selector(recoverShortcut), keyEquivalent: "")
  private var recovery: ShortcutRecovery? {
    didSet {
      recoveryItem.title = recovery?.title ?? ""
      recoveryItem.isHidden = recovery == nil
    }
  }
  private var sourceWindow: SourceWindow?
  private var panelTimer: Timer?
  private var panelSize = NSSize.zero
  private var request: Task<Void, Never>?
  private var target: Selection?
  @Published var showingSettings = false
  @Published private(set) var accessibilityAllowed = AXIsProcessTrusted()
  @Published var recording = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    let menu = NSMenu()
    let application = NSMenuItem()
    menu.addItem(application)
    application.submenu = NSMenu()
    application.submenu?.addItem(
      withTitle: "Quit AI Shortcuts", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenuItem()
    menu.addItem(edit)
    edit.submenu = NSMenu(title: "Edit")
    for (title, selector, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] {
      edit.submenu?.addItem(
        withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
    }
    let windowMenu = NSMenu(title: "Window")
    windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let windowItem = NSMenuItem()
    menu.addItem(windowItem)
    windowItem.submenu = windowMenu
    NSApp.mainMenu = menu
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    indicator = item.button.map(MenuBarIndicator.init(button:))
    item.menu = NSMenu()
    item.menu?.addItem(withTitle: "Open AI Shortcuts", action: #selector(showWindow), keyEquivalent: "")
      .target = self
    stopItem.target = self
    stopItem.isHidden = true
    item.menu?.addItem(stopItem)
    recoveryItem.target = self
    recoveryItem.isHidden = true
    item.menu?.addItem(recoveryItem)
    item.menu?.addItem(
      withTitle: "Quit AI Shortcuts", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let root = RootView().environmentObject(self).environmentObject(settings).environmentObject(computerUse)
    window = DittoWindow(
      contentRect: NSRect(origin: .zero, size: RootView.windowSize),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered,
      defer: false)
    window.delegate = self
    window.title = "AI Shortcuts"
    window.titleVisibility = .hidden
    // A transparent unified toolbar leaves room for the traffic lights beside the navigation controls.
    window.toolbarStyle = .unified
    window.toolbar = NSToolbar(identifier: "Ditto")
    window.titlebarSeparatorStyle = .none
    window.titlebarAppearsTransparent = true
    window.collectionBehavior.insert(.fullScreenPrimary)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: root.ignoresSafeArea(.container, edges: .top))
    host.sizingOptions = []
    window.contentView = host
    // Constrain the full-size content view so the toolbar counts toward the minimum height.
    NSLayoutConstraint.activate([
      host.widthAnchor.constraint(greaterThanOrEqualToConstant: RootView.minimumSize.width),
      host.heightAnchor.constraint(greaterThanOrEqualToConstant: RootView.minimumSize.height),
    ])
    window.setContentSize(RootView.windowSize)
    window.center()
    listener.handle = { [weak self] e, proxy in self?.keyboard(e, proxy: proxy) ?? false }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(frontmostAppChanged), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    refreshAccessibility()
    showWindow()
  }
  func applicationDidBecomeActive(_ notification: Notification) { refreshAccessibility() }
  @objc private func frontmostAppChanged(_ notification: Notification) {
    if target != nil { refreshPanel() }
    // The user can grant access in System Settings, then go straight to their text editor.
    if !listener.isListening { refreshAccessibility() }
    // Let Chromium populate its accessibility tree before the first Tab reaches the event tap.
    if accessibilityAllowed, let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
      let application = AXUIElementCreateApplication(app.processIdentifier)
      AXUIElementSetMessagingTimeout(application, 0.1)
      Selection.requestCharacterPositions(in: application)
    }
  }
  func refreshAccessibility() {
    let allowed = AXIsProcessTrusted()
    if accessibilityAllowed != allowed { accessibilityAllowed = allowed }
    if allowed { listener.start() }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    showWindow()
    return true
  }
  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    menu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "").target = window
    return menu
  }

  func windowWillClose(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
  }

  @objc func showWindow() {
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    if window?.isMiniaturized == true { window?.deminiaturize(nil) }
    fitWindowToScreen()
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  /// Shrinks the window to the display it opens on, so a small or scaled-up screen doesn't cut off the bottom.
  private func fitWindowToScreen() {
    guard let window, !window.styleMask.contains(.fullScreen),
      let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
    let minimum = window.frameRect(forContentRect: NSRect(origin: .zero, size: RootView.minimumSize)).size
    if let frame = window.frame.fitted(in: visible, minimum: minimum) { window.setFrame(frame, display: true) }
  }
  func allowAccess() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    refreshAccessibility()
  }

  private func keyboard(_ e: NSEvent, proxy: CGEventTapProxy) -> Bool {
    if e.type == .keyUp && swallowed.remove(e.keyCode) != nil { return true }
    if e.type == .keyDown && swallowed.contains(e.keyCode) { return true }
    if awaitingInsertion, e.type == .keyDown {
      let dismiss = e.keyCode == 53 && e.modifierFlags.intersection(BindingKey.mask).isEmpty
        && target.map { currentSource(for: $0) != nil } == true
      closePanel()
      if dismiss {
        swallowed.insert(e.keyCode)
        return true
      }
    }
    let enabled = settings.onboarded && !recording
    let availableActions = settings.actions.filter {
      (!NSApp.isActive || $0.input == .screenArea) && ($0.result != .computerUse || computerUse.ready)
    }
    let tabActions = availableActions.filter { $0.shortcut == .doubleTab }
    if doubleTab.handle(e, proxy: proxy, enabled: enabled && !tabActions.isEmpty, capture: { app in
      if let action = tabActions.first(where: { !$0.needsSelectionContext }) {
        return (action, nil)
      }
      if let action = tabActions.first(where: { $0.result == .insert }), let target = Selection.atCursor(in: app) {
        return (action, target)
      }
      if let action = tabActions.first(where: { $0.result != .insert }), let target = Selection.forSelectedText(in: app) {
        return (action, target)
      }
      return nil
    }, perform: { action, target in
      swallowed.insert(e.keyCode)
      run([action], captured: target)
    }) { return true }
    if e.type == .keyUp { return false }
    if e.type == .keyDown, e.keyCode == 53, !stopItem.isHidden, NSApp.modalWindow == nil,
      e.modifierFlags.intersection(BindingKey.mask).isEmpty {
      stopComputerUse()
      swallowed.insert(e.keyCode)
      return true
    }
    if e.type == .keyDown, e.keyCode == 53, panel?.isVisible == true,
      e.modifierFlags.intersection(BindingKey.mask).isEmpty {
      if let target, currentSource(for: target) == nil { return false }
      closePanel()
      swallowed.insert(e.keyCode)
      return true
    }
    if enabled, e.type == .keyDown, e.keyCode == 53, shortcutToast.hasVisibleError,
      e.modifierFlags.intersection(BindingKey.mask).isEmpty {
      dismissShortcutToast()
      swallowed.insert(e.keyCode)
      return true
    }
    guard enabled else {
      taps.reset()
      return false
    }
    let found: [TextAction]
    if e.type == .flagsChanged {
      guard e.modifierFlags.intersection([.command, .option, .shift]).isEmpty else {
        taps.reset()
        return false
      }
      guard
        taps.update(code: e.keyCode, pressed: e.modifierFlags.contains(.control), time: e.timestamp)
      else { return false }
      found = availableActions.filter { $0.shortcut == .doubleControl }
    } else if e.type == .keyDown {
      taps.reset()
      found = availableActions.filter { $0.shortcut?.matches(e) == true }
    } else {
      return false
    }
    guard !found.isEmpty else { return false }
    if e.type == .keyDown { swallowed.insert(e.keyCode) }
    DispatchQueue.main.async { self.run(found) }
    return e.type == .keyDown
  }

  private func configuredProvider(for action: TextAction) throws -> Provider {
    guard let provider = action.provider(default: settings.provider) else {
      throw DittoError("Choose an AI account in Settings.")
    }
    guard settings.configured.contains(provider) || settings.provider == provider else {
      throw DittoError("Reconnect \(provider.rawValue) in Settings to run this action.")
    }
    return provider
  }

  private func runScreenArea(_ action: TextAction) {
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    request = Task {
      do {
        let provider = try configuredProvider(for: action)
        guard let screenshot = try await WindowScreenshot.selectArea(for: provider) else { return }
        try Task.checkCancellation()
        indicator?.show(.working(action.name))
        let result = try await provider.generate(instruction: action.prompt, selection: "",
          options: action.generation[provider] ?? .init(), screenshot: screenshot)
        try Task.checkCancellation()
        do {
          try copyResult(result)
        } catch {
          showShortcutError(error.localizedDescription, on: screen, recovery: .copy(result))
          return
        }
        completeShortcut("Result copied", on: screen)
      } catch {
        if !Task.isCancelled {
          showShortcutError(error.localizedDescription, on: screen,
            recovery: error is ScreenRecordingPermissionError ? .screenRecording : nil)
        }
      }
    }
  }

  @objc func stopComputerUse() {
    if !stopItem.isHidden { closePanel() }
  }

  private func runComputerUse(_ action: TextAction, in app: NSRunningApplication, source: SourceWindow?, on screen: NSScreen?) {
    guard computerUse.ready else { return }
    guard let source, let prompt = action.prompt?.nonBlank else {
      showShortcutError("Choose a window and add a prompt for Computer use.", on: screen)
      return
    }
    stopItem.isHidden = false
    indicator?.show(.working(action.name))
    request = Task {
      do {
        let provider = try configuredProvider(for: action)
        let executable = try await computerUse.executable()
        let driver = CuaDriver(executable: executable, pid: app.processIdentifier,
          window: source.number, bundleID: app.bundleIdentifier)
        let result = try await ComputerUse.run(driver: driver, task: prompt) { request in
          try await provider.generate(instruction: nil, selection: request,
            options: action.generation[provider] ?? .init())
        } approve: { question in
          guard !Task.isCancelled, !app.isTerminated, source.exists else { return false }
          let alert = NSAlert()
          alert.messageText = question
          alert.informativeText = "\(action.name) • \(app.localizedName ?? "Computer use")"
          alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
          alert.addButton(withTitle: "Allow")
          NSApp.activate(ignoringOtherApps: true)
          return alert.runModal() == .alertSecondButtonReturn
        }
        try Task.checkCancellation()
        completeShortcut(result, on: screen)
      } catch {
        guard !Task.isCancelled else { return }
        if error is CancellationError { closePanel() }
        else { showShortcutError(error.localizedDescription, on: screen) }
      }
    }
  }

  private func run(_ actions: [TextAction], captured: Selection? = nil) {
    closePanel()
    dismissShortcutToast()
    recovery = nil
    if let area = actions.first(where: { $0.input == .screenArea }) {
      runScreenArea(area)
      return
    }
    guard let sourceApp = NSWorkspace.shared.frontmostApplication else {
      showShortcutError("Bring the app with your selection to the front.", on: NSScreen.main)
      return
    }
    let originalSource = SourceWindow.frontmost(in: sourceApp.processIdentifier)
    let screen = originalSource.flatMap { source in
      NSScreen.screens.first { $0.frame.contains(NSPoint(x: source.frame.midX, y: source.frame.midY)) }
    } ?? NSScreen.main
    if let action = actions.first(where: { $0.result == .computerUse }) {
      runComputerUse(action, in: sourceApp, source: originalSource, on: screen)
      return
    }
    let insertionAction = actions.first { $0.result == .insert }
    let selectionAction = actions.first { $0.result != .insert }
    request = Task {
      do {
        let selected: TextAction
        let selection: Selection
        if let action = insertionAction, let cursor = captured ?? Selection.atCursor(in: sourceApp),
          cursor.cursorStillCurrent {
          selected = action
          selection = cursor
          Selection.requestCharacterPositions(in: AXUIElementCreateApplication(cursor.pid))
        } else if let action = selectionAction {
          selected = action
          if let captured {
            guard captured.shortcutTargetStillCurrent else { return }
            selection = captured
          } else {
            selection = try await Selection.capture(from: sourceApp)
          }
        } else {
          if captured == nil { throw DittoError("Place the cursor in the text with no selection.") }
          return
        }
        try Task.checkCancellation()
        let provider = try configuredProvider(for: selected)
        var screenshot: WindowScreenshot?
        if selected.input == .textAndWindow {
          guard let source = originalSource else { throw DittoError("Bring the window you want to capture to the front.") }
          screenshot = try await WindowScreenshot.capture(source: source, selection: selection, for: provider)
          try Task.checkCancellation()
          if selection.draft != nil && !selection.cursorStillCurrent { return }
        }
        if selected.result == .session {
          try await provider.openSession(action: selected, selection: selection.text, screenshot: screenshot, in: settings.terminal.availableOrDefault)
          if !Task.isCancelled { completeShortcut("Session opened", on: screen) }
          return
        }
        guard let source = SourceWindow.frontmost(in: selection.pid),
          selected.input != .textAndWindow || source.number == originalSource?.number else {
          throw DittoError("Bring the window with your selected text to the front and try again.")
        }
        sourceWindow = source
        target = selection
        awaitingInsertion = selected.result == .insert
        indicator?.show(.working(selected.name))
        present(
          LoadingPill(title: selected.name == "Polish" ? "Polishing" : selected.name),
          size: NSSize(width: selected.name == "Polish" ? 110 : 170, height: 32))
        let result = try await provider.generate(
          instruction: selection.draft == nil ? selected.prompt : nil,
          selection: try selection.draft?.prompt(instruction: selected.prompt) ?? selection.text,
          options: selected.generation[provider] ?? .init(), screenshot: screenshot)
        try Task.checkCancellation()
        if selection.draft != nil {
          guard currentSource(for: selection) != nil, selection.cursorStillCurrent else {
            closePanel()
            return
          }
          let insertion = try CursorDraft.insertion(from: result)
          awaitingInsertion = false
          guard try await selection.insert(insertion) else {
            try Task.checkCancellation()
            throw DittoError("Couldn’t insert the completion in this editor.")
          }
          try Task.checkCancellation()
          completeShortcut("Text inserted", on: screen)
          return
        }
        var replaced = false
        do {
          if selected.result == .replace && selection.canReplace {
            guard currentSource(for: selection) != nil else {
              throw DittoError("The original window is no longer focused.")
            }
            replaced = try await selection.replaceIfEditable(with: result)
          }
          if !replaced {
            try copyResult(result)
          }
        } catch {
          if Task.isCancelled { return }
          showShortcutError(error.localizedDescription, on: screen, recovery: .copy(result))
          return
        }
        completeShortcut(replaced ? "Text replaced" : "Result copied", on: screen)
      } catch {
        if !Task.isCancelled {
          let recovery: ShortcutRecovery? = error is ScreenRecordingPermissionError ? .screenRecording : nil
          showShortcutError(error.localizedDescription, on: screen, recovery: recovery)
        }
      }
    }
  }

  private func closePanel() {
    stopItem.isHidden = true
    awaitingInsertion = false
    indicator?.show(.idle)
    request?.cancel()
    request = nil
    panelTimer?.invalidate()
    panelTimer = nil
    sourceWindow = nil
    panel?.orderOut(nil)
    panel = nil
    target = nil
  }
  private func present<V: View>(_ content: V, size: NSSize) {
    panel?.orderOut(nil)
    let p = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.level = .normal
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.hidesOnDeactivate = false
    p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
    p.contentView = NSHostingView(rootView: content.frame(maxWidth: .infinity, maxHeight: .infinity))
    panel = p
    panelSize = size
    if panelTimer == nil {
      let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.refreshPanel() }
      }
      RunLoop.main.add(timer, forMode: .common)
      panelTimer = timer
    }
    refreshPanel()
  }

  private func currentSource(for target: Selection) -> SourceWindow? {
    guard let current = SourceWindow.frontmost(in: target.pid),
      current.number == sourceWindow?.number, target.isSourceWindowFocused
    else { return nil }
    return current
  }

  private func refreshPanel() {
    guard let panel, let target, let sourceWindow else { return }
    if awaitingInsertion, !target.cursorStillCurrent { closePanel(); return }
    guard let current = currentSource(for: target) else {
      if panel.isVisible { panel.orderOut(nil) }
      if !sourceWindow.exists { closePanel() }
      return
    }
    let bounds = target.screenBounds
    let anchor = NSPoint(x: bounds?.midX ?? current.frame.midX, y: bounds?.midY ?? current.frame.midY)
    let screens = NSScreen.screens.filter { $0.visibleFrame.intersects(current.frame) }
    let screen = screens.first { $0.frame.contains(anchor) } ?? screens.first
    guard let screen,
      let rect = SourceWindow.panelFrame(size: panelSize, selection: bounds,
        current: current.frame, visible: screen.visibleFrame)
    else { panel.orderOut(nil); return }
    if panel.frame != rect { panel.setFrame(rect, display: true) }
    if !panel.isVisible {
      panel.order(.above, relativeTo: current.number)
    }
  }
  private enum ShortcutRecovery {
    case copy(String)
    case screenRecording

    var title: String {
      switch self {
      case .copy: "Copy result"
      case .screenRecording: "Screen Recording settings"
      }
    }
  }

  func dismissShortcutToast() {
    shortcutToast.dismiss()
  }

  private func completeShortcut(_ message: String, on screen: NSScreen?) {
    closePanel()
    indicator?.show(.done(message))
    if settings.showShortcutToasts, let screen {
      shortcutToast.show(ToastMessage(text: message), on: screen)
    }
  }

  private func showShortcutError(_ message: String, on screen: NSScreen?, recovery: ShortcutRecovery? = nil) {
    closePanel()
    self.recovery = recovery
    indicator?.show(.failed(message))
    if settings.showShortcutToasts, let screen {
      shortcutToast.show(ToastMessage(text: message, isError: true), on: screen, actionTitle: recovery?.title) {
        [weak self] in self?.recoverShortcut()
      }
    }
  }

  @objc private func recoverShortcut() {
    guard let recovery else { return }
    dismissShortcutToast()
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    switch recovery {
    case .copy(let result):
      do {
        try copyResult(result)
        self.recovery = nil
        completeShortcut("Result copied", on: screen)
      } catch {
        showShortcutError(error.localizedDescription, on: screen, recovery: recovery)
      }
    case .screenRecording:
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
  }

  private func copyResult(_ result: String) throws {
    NSPasteboard.general.clearContents()
    guard NSPasteboard.general.setString(result, forType: .string) else {
      throw DittoError("Couldn’t copy the result to the clipboard.")
    }
  }
}

struct LoadingPill: View {
  let title: String
  @Environment(\.accessibilityReduceMotion) var reduce
  var body: some View {
    HStack(spacing: 7) {
      TimelineView(.animation(minimumInterval: 1 / 20, paused: reduce)) { time in
        HStack(spacing: 2) {
          ForEach(0..<3) { n in
            Circle().fill(
              .white.opacity(
                reduce
                  ? 1 : 0.65 + 0.35 * cos(time.date.timeIntervalSinceReferenceDate * 6 - Double(n)))
            ).frame(width: 4, height: 4)
          }
        }.frame(width: 21, height: 21).background(.blue, in: Circle())
      }
      Text(title).bold().font(.system(size: 13)).lineLimit(1)
    }.padding(.leading, 5).padding(.trailing, 11).frame(height: 31).background(
      Color(nsColor: .textBackgroundColor), in: Capsule()
    ).overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
  }
}
