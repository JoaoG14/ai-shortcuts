import SwiftUI

extension Font {
  static func rounded(_ size: CGFloat, _ weight: Weight = .bold) -> Font {
    .system(size: size, weight: weight, design: .rounded)
  }
}
struct ActionIcon: View {
  var action: TextAction
  var size: CGFloat = 34
  var body: some View {
    Group {
      if action.icon == "textformat.abc" {
        Text(verbatim: "Abc").font(.rounded(size * 0.38, .bold))
      } else {
        Image(systemName: action.icon).font(.system(size: size * 0.47, weight: .semibold))
      }
    }
    .foregroundStyle(.white)
    .frame(width: size, height: size).background(action.color, in: Circle())
    .accessibilityHidden(true)
  }
}

struct ShortcutKeycaps: View {
  @Environment(\.colorScheme) private var scheme
  let shortcut: BindingKey

  private var keys: [String] {
    if shortcut == .doubleControl || shortcut == .doubleTab { return [shortcut.label] }
    var parts = shortcut.label.split(separator: " ").map(String.init)
    if shortcut.code == 49 { parts.append("Space") }
    return parts
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6)
    let dark = scheme == .dark
    let face = dark ? Color(white: 0.20) : Color(red: 0.98, green: 0.98, blue: 0.984)
    let rim = dark ? Color(white: 0.30) : Color(red: 0.886, green: 0.890, blue: 0.902)
    let edge = dark ? Color(white: 0.10) : Color(red: 0.843, green: 0.851, blue: 0.867)
    HStack(spacing: 4) {
      ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
        Text(verbatim: key)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(dark ? Color(white: 0.84) : Color(red: 0.40, green: 0.41, blue: 0.44))
          .padding(.horizontal, shortcut == .doubleControl ? 8 : 7)
          .frame(minWidth: 24).frame(height: 23)
          .background(face, in: shape)
          .overlay(shape.strokeBorder(rim))
          .padding(.bottom, 1)
          .background(edge, in: shape)
      }
    }.fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(keys.joined(separator: " "))
  }
}
private struct PrimaryButton: ButtonStyle {
  @Environment(\.colorScheme) private var scheme
  var compact = false

  func makeBody(configuration: Configuration) -> some View {
    let fill = scheme == .dark ? Color.white : Color.primary.opacity(0.92)
    return configuration.label.font(.rounded(14, .bold))
      .padding(.horizontal, compact ? 15 : 19).frame(height: compact ? 32 : 36)
      .foregroundStyle(scheme == .dark ? Color.black : .white)
      .background(fill.opacity(configuration.isPressed ? 0.76 : 1), in: Capsule())
      .contentShape(Capsule())
  }
}

extension View {
  fileprivate func primaryButton(compact: Bool = false) -> some View {
    buttonStyle(PrimaryButton(compact: compact)).buttonPointer()
  }
}

struct RootView: View {
  /// The window opens at this size, or shorter when the display can't fit it.
  static let windowSize = CGSize(width: 760, height: 680)
  /// Narrower than this, the editor's Result picker truncates its labels.
  static let minimumSize = CGSize(width: 760, height: 540)
  /// Keeps pages readable in a widened or full-screen window.
  static let maxContentWidth: CGFloat = 920
  /// Clip margin beside the list so a dragged row's card and shadow aren't cut off.
  private static let liftRoom: CGFloat = 24
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Environment(\.colorScheme) private var scheme
  @State private var draft = TextAction.blank
  @State private var editing = false
  @State private var feedback: ToastMessage?
  @State private var installedTerminals: [SessionTerminal] = []
  @State private var actionFadeHeight: CGFloat = 0
  @State private var connection: Provider?
  @State private var showMoreProviders = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var pageAnimation: Animation? { reduceMotion ? nil : .smooth(duration: 0.24) }
  @AppStorage("onboardingStep") private var step = 0

  private var pageTitle: String {
    if app.showingSettings { return "Settings" }
    guard editing else { return "Actions" }
    return settings.actions.contains { $0.id == draft.id } ? "Edit action" : "New action"
  }

  var body: some View {
    ZStack {
      if settings.onboarded {
        mainContent.transition(.opacity)
      } else {
        onboarding.transition(.opacity)
      }
    }
    .frame(minWidth: Self.minimumSize.width, maxWidth: .infinity,
      minHeight: Self.minimumSize.height, maxHeight: .infinity)
    .background(Color(nsColor: .textBackgroundColor))
    .animation(onboardingAnimation, value: settings.onboarded)
    .sheet(item: $connection) { provider in
      ConnectionView(provider: provider) { if !settings.onboarded { step = 2 } }
    }
  }

  private var mainContent: some View {
    VStack(spacing: 0) {
      HStack {
        Spacer()
        if app.showingSettings || editing {
          Button {
            if app.showingSettings { app.showingSettings = false } else { editing = false }
          } label: {
            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
              .frame(width: 30, height: 30).background(.gray.opacity(0.10), in: Circle())
          }
          .buttonStyle(.plain).buttonPointer().keyboardShortcut(.cancelAction)
          .accessibilityLabel(app.showingSettings ? "Close Settings" : "Close action editor")
        } else {
          Button { app.showingSettings = true } label: {
            Label("Settings", systemImage: "gearshape")
              .font(.system(size: 12, weight: .semibold))
              .padding(.horizontal, 11).frame(height: 30)
              .background(.gray.opacity(0.10), in: Capsule())
          }.buttonStyle(.plain).buttonPointer()
        }
      }
      .padding(.trailing, 24).frame(height: 59)
      .animation(pageAnimation, value: app.showingSettings || editing)
      .toast($feedback, alignment: .center)
      .onChange(of: editing || app.showingSettings) { _, leavingActions in
        if leavingActions || feedback?.isError == true { feedback = nil }
      }
      .onChange(of: draft.shortcut) { _, _ in
        if feedback?.isError == true { feedback = nil }
      }
      .onChange(of: draft.result) { _, _ in
        if feedback?.isError == true { feedback = nil }
      }
      VStack(spacing: 0) {
        pageHeader
        ZStack {
          if !app.showingSettings && editing {
            EditorView(draft: $draft) {
              editing = false
            }
              .padding(.top, 16)
              .transition(.opacity.combined(with: .offset(x: 22)))
          } else {
            mainPage(settingsOpen: app.showingSettings)
              .transition(.opacity.combined(with: .offset(x: -14)))
          }
        }
        .animation(pageAnimation, value: editing)
        .animation(pageAnimation, value: app.showingSettings)
      }
      .padding(.horizontal, 60)
      .frame(maxWidth: Self.maxContentWidth)
      .padding(.top, 8)
    }
  }

  private var onboardingAnimation: Animation {
    reduceMotion ? .easeOut(duration: 0.14) : .smooth(duration: 0.24)
  }

  private var stepTransition: AnyTransition {
    guard !reduceMotion else { return .opacity }
    return .asymmetric(
      insertion: .opacity.combined(with: .offset(x: 18)),
      removal: .opacity.combined(with: .offset(x: -12)))
  }

  private var onboarding: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        ForEach(0..<4) { index in
          Capsule().fill(index == step ? Color.primary : .gray.opacity(0.23)).frame(
            width: index == step ? 18 : 6, height: 6)
        }
      }.frame(height: 56)
      .animation(reduceMotion ? nil : onboardingAnimation, value: step)
      ZStack {
        VStack(spacing: 0) {
          switch step {
          case 0:
            Spacer()
            WelcomeKeys().padding(.bottom, 47)
            Text("Welcome to AI Shortcuts").font(.rounded(45, .heavy))
            Text("Polish selected text with a double-tap of left Control.").foregroundStyle(
              .secondary)
            Button("Get started  →") { step = 1 }.primaryButton().padding(.top, 27)
            Spacer()
          case 1:
            Text("Connect your AI").font(.rounded(35, .heavy)).padding(.top, 20)
            Text("Choose the account you want to use with AI Shortcuts.").foregroundStyle(.secondary)
              .padding(.top, 4)
            ScrollView { providerRows }
              .frame(width: 410)
              .frame(maxHeight: 340)
              .padding(.top, 16)
            Button("Set up later") { step = 2 }.buttonStyle(.plain).buttonPointer().foregroundStyle(
              .secondary
            ).padding(20)
            Spacer()
          case 2:
            AccessibilityStep {
              if settings.provider != nil { step = 3 } else { settings.onboarded = true }
            }
          default: PracticeView { settings.onboarded = true }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(step)
        .transition(stepTransition)
      }
      .clipped()
      .animation(onboardingAnimation, value: step)
    }
  }

  private var pageHeader: some View {
    HStack {
      ZStack(alignment: .leading) {
        Text(pageTitle).font(.rounded(34, .heavy)).lineLimit(1)
          .foregroundStyle(scheme == .dark ? Color.white : .primary)
          .accessibilityAddTraits(.isHeader).transition(.blurReplace).id(pageTitle)
      }
      .animation(reduceMotion ? nil : .smooth(duration: 0.30), value: pageTitle)
      Spacer()
      if !app.showingSettings {
        let enabled = !editing || !app.recording
        Button(action: performHeaderAction) {
          ZStack {
            if editing {
              Text("Save action").transition(.blurReplace)
            } else {
              Label("New action", systemImage: "plus").transition(.blurReplace)
            }
          }
        }
        .primaryButton(compact: true)
        .disabled(!enabled).opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(editing ? "Save action" : "New action")
        .animation(pageAnimation, value: editing)
      }
    }
    .frame(height: 57)
    .animation(pageAnimation, value: app.showingSettings)
  }

  private func performHeaderAction() {
    if !editing {
      draft = .blank
      editing = true
      return
    }
    guard draft.name.nonBlank != nil else {
      feedback = ToastMessage(text: "Enter a name for this action.", isError: true)
      return
    }
    if draft.result == .computerUse, draft.prompt?.nonBlank == nil {
      feedback = ToastMessage(text: "Describe what to do in the window.", isError: true)
      return
    }
    if let shortcut = draft.shortcut, let other = settings.actions.first(where: draft.conflicts(with:)) {
      let name = other.displayName(default: settings.provider)
      feedback = ToastMessage(text: "\(shortcut.label) is already assigned to “\(name)”. Choose another shortcut.", isError: true)
      return
    }
    draft.prompt = draft.prompt?.nonBlank
    if let index = settings.actions.firstIndex(where: { $0.id == draft.id }) {
      settings.actions[index] = draft
      feedback = ToastMessage(text: "Changes saved")
    } else {
      settings.actions.append(draft)
      feedback = ToastMessage(text: "Action created")
    }
    editing = false
  }

  private func mainPage(settingsOpen: Bool) -> some View {
    ZStack {
      ScrollView {
        VStack(spacing: 0) {
          if !settingsOpen {
            ActionList(actions: $settings.actions, provider: settings.provider) { action in
              draft = action
              editing = true
            }
          } else {
            VStack(alignment: .leading, spacing: 0) {
              Text("AI accounts").font(.rounded(15)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader).padding(.bottom, 4)
              providerRows
              ActionSelector(title: "Terminal app", choices: installedTerminals.map(\.rawValue),
                selection: Binding(get: { installedTerminals.contains(settings.terminal) ? settings.terminal.rawValue : SessionTerminal.terminal.rawValue }, set: { value in
                  if let terminal = SessionTerminal(rawValue: value) { settings.terminal = terminal }
                }), includesDefault: false) {
                  Image(systemName: "terminal").frame(width: 22)
                }
                .onAppear { installedTerminals = SessionTerminal.installed }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                  installedTerminals = SessionTerminal.installed
                }
                .padding(.top, 20)
              Toggle(isOn: $settings.showShortcutToasts) {
                Text("Shortcut toasts").font(.rounded(16))
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
                .toggleStyle(.switch).buttonPointer().accessibilityLabel("Shortcut toasts")
                .padding(.top, 20)
                .onChange(of: settings.showShortcutToasts) { _, enabled in
                  if !enabled { app.dismissShortcutToast() }
                }
              ComputerUseSettings().padding(.top, 18)
              Text("Permissions").font(.rounded(15)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader).padding(.top, 24)
              Button {
                if !app.accessibilityAllowed { app.allowAccess() }
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
              } label: {
                HStack(spacing: 13) {
                  Image(systemName: "accessibility").frame(width: 34, height: 34)
                    .background(.gray.opacity(0.10), in: Circle())
                  Text("Accessibility").font(.rounded(16))
                  Spacer()
                  if app.accessibilityAllowed { Circle().fill(.green).frame(width: 6, height: 6) }
                  Text(app.accessibilityAllowed ? "Allowed" : "Allow access")
                  Image(systemName: "chevron.right").font(.caption)
                }.frame(height: 53).contentShape(Rectangle())
              }.buttonStyle(.plain).buttonPointer()
            }
            .padding(.top, 8)
            .padding(.trailing, 22)
            .padding(.bottom, 36)
          }
        }
        .background { MinimalScrollbar().allowsHitTesting(false).accessibilityHidden(true) }
        .onGeometryChange(for: CGFloat.self) { content in
          guard !settingsOpen, let viewport = content.bounds(of: .scrollView) else { return 0 }
          return min(44, max(0, content.size.height - viewport.maxY))
        } action: { height in
          if !settingsOpen { actionFadeHeight = height }
        }
        .padding(.horizontal, Self.liftRoom)
      }
      .overlay(alignment: .bottom) {
        if !settingsOpen {
          let background = Color(nsColor: .textBackgroundColor)
          LinearGradient(colors: [background.opacity(0), background],
            startPoint: .top, endPoint: .bottom)
            .frame(height: actionFadeHeight)
            .padding(.leading, Self.liftRoom)
            .padding(.trailing, Self.liftRoom + 16)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .id(settingsOpen)
      .transition(.opacity.combined(with: .offset(x: settingsOpen ? 14 : -14)))
    }
    .clipped()
    .padding(.horizontal, -Self.liftRoom)
    .animation(pageAnimation, value: settingsOpen)
  }

  private var providerRows: some View {
    VStack(spacing: 0) {
      providerList(Provider.featured)
      Button {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.18)) { showMoreProviders.toggle() }
      } label: {
        HStack(spacing: 8) {
          Text(showMoreProviders ? "Fewer providers" : "More providers")
            .font(.rounded(15, .semibold))
          Spacer()
          Image(systemName: "chevron.down")
            .font(.system(size: 11, weight: .bold))
            .rotationEffect(.degrees(showMoreProviders ? 180 : 0))
        }
        .foregroundStyle(.secondary)
        .frame(height: settings.onboarded ? 44 : 48)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain).buttonPointer()
      .accessibilityLabel(showMoreProviders ? "Fewer providers" : "More providers")
      if showMoreProviders {
        providerList(Provider.more)
      }
    }
    .onAppear {
      if Provider.more.contains(where: { settings.configured.contains($0) || settings.provider == $0 }) {
        showMoreProviders = true
      }
    }
  }

  private func providerList(_ providers: [Provider]) -> some View {
    ForEach(providers) { provider in
      Button {
        if settings.configured.contains(provider), settings.provider != provider {
          settings.provider = provider
          if !settings.onboarded { step = 2 }
        } else {
          connection = provider
        }
      } label: {
        HStack(spacing: 13) {
          ProviderMark(provider: provider)
          Text(provider.rawValue).font(.rounded(16))
          Spacer()
          Text(
            settings.provider == provider
              ? "✓  Default" : settings.configured.contains(provider) ? "Set as default" : "Connect"
          )
          .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).frame(height: 32)
          .foregroundStyle(settings.provider == provider ? Color.accentColor : .primary)
          .background(settings.provider == provider ? Color.accentColor.opacity(0.09) : .gray.opacity(0.09), in: Capsule())
        }.frame(height: settings.onboarded ? 53 : 55).contentShape(Rectangle())
      }.buttonStyle(.plain).buttonPointer()
    }
  }
}
private struct WelcomeKeys: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var appeared = false

  var body: some View {
    let visible = appeared || reduceMotion
    HStack(alignment: .bottom, spacing: 12) {
      ForEach(Array([1, 2, 0, 3, 4].enumerated()), id: \.offset) { i, n in
        let a = TextAction.defaults[n]
        let side: CGFloat = [68, 77, 88, 77, 68][i]
        let archOffset: CGFloat = [23, 2, -5, 2, 23][i]
        Image(systemName: a.icon).font(.system(size: side * 0.40, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: side, height: side)
          .background(a.color.gradient, in: RoundedRectangle(cornerRadius: 17))
          .shadow(color: a.color.opacity(0.5), radius: 0, y: 4)
          .rotationEffect(.degrees(Double(i - 2) * 7), anchor: .bottom)
          .offset(y: archOffset + (visible ? 0 : 10))
          .opacity(visible ? 1 : 0)
          .animation(.smooth(duration: 0.24).delay(0.04 * Double(abs(i - 2))), value: appeared)
      }
    }
    .onAppear { appeared = true }
    .accessibilityHidden(true)
  }
}

private struct AccessibilityStep: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject var app: AppController
  @State private var requested = false
  let finish: () -> Void

  var body: some View {
    VStack(spacing: 18) {
      Image(systemName: app.accessibilityAllowed ? "checkmark.circle.fill" : "accessibility")
        .font(.system(size: 48, weight: .medium))
        .foregroundStyle(app.accessibilityAllowed ? Color.green : .blue)
        .accessibilityHidden(true)
      Text(app.accessibilityAllowed ? "Accessibility is enabled" : "Allow Accessibility")
        .font(.rounded(32, .heavy))
      Text(app.accessibilityAllowed
        ? "AI Shortcuts can now use your shortcuts in other apps."
        : "AI Shortcuts needs access to read and replace the text you select.")
        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 355)
      if app.accessibilityAllowed {
        Button("Continue", action: finish).primaryButton()
      } else {
        Button(requested ? "Open Accessibility Settings" : "Allow access") {
          if requested {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
          } else {
            requested = true
            app.allowAccess()
          }
        }.primaryButton()
        if requested {
          Text("In System Settings, turn on AI Shortcuts under Accessibility.")
            .font(.caption).foregroundStyle(.secondary)
        }
        Button("Set up later", action: finish).buttonStyle(.plain).buttonPointer().foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentTransition(.opacity)
    .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: requested)
    .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: app.accessibilityAllowed)
    .task(id: requested && !app.accessibilityAllowed) {
      while requested && !app.accessibilityAllowed && !Task.isCancelled {
        app.refreshAccessibility()
        try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(200))
      }
    }
  }
}
struct ProviderMark: View {
  let provider: Provider
  private var background: Color {
    switch provider {
    case .chatGPT, .gemini, .ollama, .mistral: return .white
    case .claude: return Color(red: 0.85, green: 0.47, blue: 0.34)
    case .grok, .openCode: return .black
    case .deepSeek: return Color(red: 0.30, green: 0.42, blue: 1)
    case .qwen: return Color(red: 0.40, green: 0.22, blue: 0.72)
    case .copilot: return Color(red: 0.13, green: 0.16, blue: 0.20)
    }
  }
  private var usesLightMark: Bool {
    switch provider {
    case .grok, .openCode, .deepSeek, .qwen, .copilot: true
    case .chatGPT, .claude, .gemini, .ollama, .mistral: false
    }
  }
  var body: some View {
    Group {
      if let url = Bundle.module.url(
        forResource: provider.rawValue, withExtension: provider == .gemini ? "png" : "svg", subdirectory: "Marks"),
        let mark = NSImage(contentsOf: url)
      {
        Image(nsImage: mark).renderingMode(.original).resizable().scaledToFit().frame(width: 22, height: 22)
      } else {
        Text(String(provider.rawValue.prefix(1))).bold()
          .foregroundStyle(usesLightMark ? Color.white : Color.black)
      }
    }
    .frame(width: 34, height: 34).background(background, in: Circle())
    .accessibilityHidden(true)
  }
}

struct ConnectionView: View {
  @EnvironmentObject var settings: Settings
  @Environment(\.dismiss) var dismiss
  let provider: Provider
  let connected: () -> Void
  private enum Phase { case checking, install, signIn, signingIn, waitingInTerminal }
  @State private var phase = Phase.checking
  @State private var attempt = 0
  @State private var retryOnReturn = false
  @State private var feedback: ToastMessage?

  var body: some View {
    VStack(spacing: 16) {
      ProviderMark(provider: provider)
      Text(provider.rawValue).font(.rounded(26))
      if settings.configured.contains(provider) {
        Button("Remove from AI Shortcuts") {
          settings.configured.remove(provider)
          if settings.provider == provider {
            settings.provider = Provider.allCases.first(where: settings.configured.contains)
          }
          dismiss()
        }.buttonPointer()
      } else {
        switch phase {
        case .checking, .signingIn:
          ProgressView().controlSize(.small)
          Text(phase == .checking ? "Checking account…" : "Finish signing in in your browser.")
            .foregroundStyle(.secondary)
        case .install:
          Button("Get " + provider.tool) {
            retryOnReturn = NSWorkspace.shared.open(provider.installURL)
            if !retryOnReturn { feedback = ToastMessage(text: "Couldn’t open the installation guide.", isError: true) }
          }.primaryButton()
        case .signIn:
          Button(provider == .ollama ? "Check Ollama" : "Sign in with " + provider.rawValue) {
            phase = .signingIn
            attempt += 1
          }.primaryButton()
        case .waitingInTerminal:
          Text("Finish signing in with \(settings.terminal.availableOrDefault.rawValue), then return to AI Shortcuts.").foregroundStyle(.secondary)
        }
        if phase == .signIn || phase == .waitingInTerminal {
          Button("Check again") { checkAgain() }.buttonStyle(.plain).buttonPointer()
        }
      }
      Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.plain).buttonPointer()
    }
    .padding(30).padding(.top, 28).frame(width: 360)
    .toast($feedback, topInset: 10, maxWidth: 330)
    .task(id: attempt) { await connect() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      if retryOnReturn { checkAgain() }
    }
  }

  private func checkAgain() {
    retryOnReturn = false
    phase = .checking
    attempt += 1
  }

  @MainActor private func connect() async {
    guard !settings.configured.contains(provider) else { return }
    feedback = nil
    guard let executable = provider.executable else {
      phase = .install
      return
    }
    do {
      if phase == .checking {
        if try await provider.hasSession(using: executable) {
          try Task.checkCancellation()
          useAccount()
          return
        }
        try Task.checkCancellation()
      }
      if provider.opensSignInInTerminal {
        phase = .waitingInTerminal
        retryOnReturn = true
        try await provider.openTerminalSignIn(using: executable, in: settings.terminal.availableOrDefault)
      } else {
        phase = .signingIn
        try await provider.signIn(using: executable)
        try Task.checkCancellation()
        useAccount()
      }
    } catch {
      guard !Task.isCancelled else { return }
      retryOnReturn = false
      let message = phase == .checking ? "Couldn’t verify this account." : error.localizedDescription
      feedback = ToastMessage(text: message, isError: true)
      phase = .signIn
    }
  }

  private func useAccount() {
    settings.configured.insert(provider)
    settings.provider = provider
    connected()
    dismiss()
  }
}

struct PracticeView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject var app: AppController
  @EnvironmentObject var settings: Settings
  let finish: () -> Void
  @State private var selectedRange = NSRange(location: 0, length: 0)
  @State private var result = ""
  @State private var busy = false
  @State private var feedback: ToastMessage?
  @State private var monitor: Any?
  @State private var task: Task<Void, Never>?
  let sample = "i didnt sent the files you asks for."
  func run() {
    guard !settings.onboarded, !busy, result.isEmpty, let provider = settings.provider,
      selectedRange.length > 0, let range = Range(selectedRange, in: sample)
    else { return }
    busy = true
    feedback = nil
    app.indicator?.show(.working("Polish"))
    task = Task {
      do {
        let polished = try await provider.generate(
          instruction: TextAction.defaults[0].prompt, selection: String(sample[range]))
        try Task.checkCancellation()
        result = sample.replacingCharacters(in: range, with: polished)
        app.indicator?.show(.done("Sample polished"))
      } catch {
        guard !Task.isCancelled else { return }
        feedback = ToastMessage(text: error.localizedDescription, isError: true)
        app.indicator?.show(.failed(error.localizedDescription))
      }
      busy = false
    }
  }
  var body: some View {
    VStack(spacing: 21) {
      Text(result.isEmpty ? "Try your first shortcut" : "Your first polish").font(
        .rounded(35, .heavy))
      Text(result.isEmpty
        ? (selectedRange.length == 0 ? "Select some text in the sentence below." : "Double-tap left Control to polish your selection.")
        : "Try it next on a sentence in Notes or Mail.")
        .foregroundStyle(.secondary)
      ZStack {
        if result.isEmpty {
          PracticeSentence(text: sample, selection: $selectedRange)
            .frame(height: 38)
        } else {
          Text(result).font(.system(size: 24, weight: .medium)).multilineTextAlignment(.center)
        }
      }
      .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 100)
      .background(Color(nsColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 18))
      ZStack {
        if busy {
          LoadingPill(title: "Polishing")
        } else if result.isEmpty && selectedRange.length > 0 {
          PracticeShortcutHint()
        }
      }.frame(height: 81)
      if result.isEmpty {
        Button("Skip", action: finish).buttonStyle(.plain)
          .foregroundStyle(.secondary).buttonPointer()
      } else {
        Button("Open Actions", action: finish).primaryButton()
      }
    }.padding(.horizontal, 60).frame(maxWidth: RootView.maxContentWidth)
      .padding(.top, 61).frame(maxHeight: .infinity, alignment: .top)
      .toast($feedback, topInset: 8)
      .contentTransition(.opacity)
      .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: busy)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selectedRange.length > 0)
      .onAppear {
        var taps = ControlTaps()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { e in
          if e.type == .flagsChanged
            && e.modifierFlags.intersection([.command, .option, .shift]).isEmpty
          {
            if taps.update(
              code: e.keyCode, pressed: e.modifierFlags.contains(.control), time: e.timestamp)
            {
              run()
            }
          } else {
            taps.reset()
          }
          return e
        }
      }.onDisappear {
        if let monitor { NSEvent.removeMonitor(monitor) }
        task?.cancel()
        if busy { app.indicator?.show(.idle) }
      }
  }
}

private struct PracticeShortcutHint: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let key = RoundedRectangle(cornerRadius: 15)
    let dark = scheme == .dark
    let top = dark ? Color(red: 0.23, green: 0.31, blue: 0.38) : .white
    let bottom = dark ? Color(red: 0.15, green: 0.21, blue: 0.27) : Color(red: 0.93, green: 0.96, blue: 0.99)
    let rim = dark ? Color(red: 0.32, green: 0.42, blue: 0.51) : Color(red: 0.78, green: 0.86, blue: 0.92)
    let edge = dark ? Color(red: 0.11, green: 0.15, blue: 0.20) : Color(red: 0.76, green: 0.83, blue: 0.89)
    HStack(spacing: 13) {
      VStack(alignment: .leading, spacing: 0) {
        Image(systemName: "control").resizable().fontWeight(.semibold)
          .frame(width: 18, height: 11)
        Spacer()
        Text("control").font(.rounded(14, .semibold))
      }
      .foregroundStyle(dark ? Color(red: 0.78, green: 0.88, blue: 0.97) : Color(red: 0.22, green: 0.41, blue: 0.52))
      .padding(13).frame(width: 96, height: 74, alignment: .leading)
      .background(LinearGradient(colors: [top, bottom],
        startPoint: .topLeading, endPoint: .bottomTrailing), in: key)
      .overlay(key.strokeBorder(rim))
      .padding(.bottom, 7)
      .background(edge, in: key)
      .shadow(color: .black.opacity(0.06), radius: 4, y: 3)
      Text(verbatim: "×2").font(.rounded(20, .semibold))
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Double-tap left Control")
  }
}

private struct PracticeSentence: NSViewRepresentable {
  let text: String
  @Binding var selection: NSRange

  func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

  func makeNSView(context: Context) -> NSTextView {
    let view = NSTextView()
    view.string = text
    view.font = .systemFont(ofSize: 24, weight: .medium)
    view.textColor = .labelColor
    view.alignment = .center
    view.isEditable = false
    view.isSelectable = true
    view.drawsBackground = false
    view.textContainerInset = NSSize(width: 0, height: 4)
    view.setAccessibilityLabel("Practice sentence")
    view.delegate = context.coordinator
    return view
  }

  func updateNSView(_ view: NSTextView, context: Context) {}

  final class Coordinator: NSObject, NSTextViewDelegate {
    @Binding var selection: NSRange
    init(selection: Binding<NSRange>) { _selection = selection }

    func textViewDidChangeSelection(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      selection = view.selectedRange()
    }
  }
}
