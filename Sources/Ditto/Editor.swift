import SwiftUI

struct EditorView: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Binding var draft: TextAction
  @Binding var message: String
  var onConnect: (Provider) -> Void = { _ in }
  let onClose: () -> Void
  @State private var monitor: Any?
  @State private var showingMoreProviders = false
  @State private var loadedCatalog: (provider: Provider, models: [ModelChoice])?
  @State private var deleting = false
  @State private var choosingIcon = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private enum Field { case name, prompt }
  @FocusState private var focusedField: Field?
  private var isExisting: Bool { settings.actions.contains { $0.id == draft.id } }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 7) {
          fieldLabel("Icon")
          Button { choosingIcon.toggle() } label: {
            HStack(spacing: 5) {
              ActionIcon(action: draft, size: 26)
              Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            }
            .frame(width: 58, height: 41)
            .background(fieldBackground(active: choosingIcon))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain).buttonPointer()
          .accessibilityLabel("Change icon").help("Change icon")
          .popover(isPresented: $choosingIcon, arrowEdge: .bottom) {
            ActionIconPicker(action: $draft)
          }
        }
        VStack(alignment: .leading, spacing: 7) {
          fieldLabel("Name")
          TextField("Action name", text: Binding(
            get: { draft.displayName(default: settings.provider) }, set: { draft.name = $0 }))
            .textFieldStyle(.plain).font(.system(size: 14)).focused($focusedField, equals: .name)
            .padding(.horizontal, 12).frame(height: 41)
            .background(fieldBackground(active: focusedField == .name))
        }
        VStack(alignment: .leading, spacing: 7) {
          fieldLabel("Shortcut")
          shortcutRecorder
        }
      }

      VStack(alignment: .leading, spacing: 7) {
        HStack {
          fieldLabel("Prompt (optional)")
          Spacer()
          let image = draft.provider(default: settings.provider)?.sendsScreenshotImage ?? true
          Toggle(image ? "Include window screenshot" : "Include screenshot text", isOn: $draft.includeScreenshot)
            .toggleStyle(.checkbox).font(.rounded(13)).buttonPointer()
            .help(image ? "Send the active window with this action." : "Read visible text on this Mac and send it with this action.")
        }
        TextEditor(text: Binding(get: { draft.prompt ?? "" }, set: { draft.prompt = $0 })).font(.system(size: 14))
          .focused($focusedField, equals: .prompt).accessibilityLabel("Prompt (optional)")
          .scrollIndicators(.never).scrollContentBackground(.hidden).padding(9)
          .background(fieldBackground(active: focusedField == .prompt))
      }

      resultSelector

      HStack(alignment: .top, spacing: 14) {
        let provider = draft.provider(default: settings.provider)
        VStack(alignment: .leading, spacing: 8) {
          ActionSelector(title: "Provider",
            choices: Provider.allCases.filter { settings.configured.contains($0) || $0 == settings.provider }.map(\.sessionName),
            selection: Binding(
              get: { draft.preferredProvider?.sessionName ?? "" },
              set: { name in draft.preferredProvider = Provider.allCases.first { $0.sessionName == name } }
            ), defaultLabel: settings.provider.map { "Default (\($0.rawValue))" } ?? "Default") {
              if let provider {
                ProviderMark(provider: provider).scaleEffect(0.75).frame(width: 26, height: 26)
              }
            }
            .frame(width: 204)
          Button {
            showingMoreProviders.toggle()
          } label: {
            HStack(spacing: 6) {
              Text("More providers")
              Spacer(minLength: 4)
              Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .rotationEffect(.degrees(showingMoreProviders ? 180 : 0))
            }
            .font(.rounded(13, .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 10).frame(width: 204, height: 32)
            .background(Color(nsColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain).buttonPointer()
          .accessibilityLabel("More providers")
          .popover(isPresented: $showingMoreProviders, arrowEdge: .top) {
            VStack(spacing: 2) {
              ForEach(Provider.more) { extra in
                let selected = draft.preferredProvider == extra
                Button {
                  draft.preferredProvider = extra
                  showingMoreProviders = false
                  if !settings.configured.contains(extra) && settings.provider != extra {
                    onConnect(extra)
                  }
                } label: {
                  HStack(spacing: 8) {
                    ProviderMark(provider: extra).scaleEffect(0.62).frame(width: 22, height: 22)
                    Text(extra.rawValue).lineLimit(1)
                    Spacer(minLength: 4)
                    if selected {
                      Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                    }
                  }
                  .font(.rounded(13, .semibold))
                  .padding(.horizontal, 8).frame(height: 32)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain).buttonPointer()
                .accessibilityAddTraits(selected ? .isSelected : [])
              }
            }
            .padding(7).frame(width: 220)
          }
        }
        generationFields(for: provider)
      }

      HStack(spacing: 10) {
        if isExisting {
          Button("Delete action", role: .destructive) { deleting = true }
            .buttonStyle(.plain).buttonPointer().foregroundStyle(.red)
            .confirmationDialog("Delete this action?", isPresented: $deleting) {
              Button("Delete", role: .destructive) {
                settings.actions.removeAll { $0.id == draft.id }
                onClose()
              }
            }
        }
        Spacer()
      }.frame(minHeight: 32)
      if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.red) }
    }
    .padding(.bottom, 24)
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
      if monitor != nil, (event.object as? NSWindow)?.delegate === app { stop() }
    }
    .onDisappear { stop() }
  }

  private var resultSelector: some View {
    VStack(alignment: .leading, spacing: 7) {
      fieldLabel("Result")
      HStack(spacing: 0) {
        ForEach(ActionResult.allCases, id: \.self) { result in
          let selected = draft.result == result
          Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.18)) { draft.result = result }
          } label: {
            Label(result.label, systemImage: result.symbol)
              .font(.rounded(13, selected ? .bold : .semibold))
              .foregroundStyle(selected ? Color.primary : .secondary)
              .frame(maxWidth: .infinity).frame(height: 31)
              .background {
                if selected {
                  RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                }
              }
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain).buttonPointer()
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      .padding(3).background(.quaternary, in: RoundedRectangle(cornerRadius: 11))
      if draft.result == .copy {
        Toggle("Open result in a window", isOn: $draft.showCopiedResult)
          .toggleStyle(.checkbox).font(.rounded(13)).buttonPointer()
          .padding(.top, 3)
      }
    }
  }

  private func generationFields(for provider: Provider?) -> some View {
    let options = Binding(
      get: { provider.flatMap { draft.generation[$0] } ?? .init() },
      set: { value in if let provider { draft.generation[provider] = value } }
    )
    let catalog = loadedCatalog.flatMap { $0.provider == provider ? $0.models : nil } ?? provider?.fallbackModels ?? []
    func efforts(for model: String) -> [String] {
      if let choice = catalog.first(where: { $0.id == model }) { return choice.efforts }
      return model.isEmpty && provider != .gemini ? catalog.first?.efforts ?? [] : []
    }
    let levels = efforts(for: options.wrappedValue.model)
    func effortLabel(_ id: String) -> String { id == "xhigh" ? "Extra high" : id.capitalized }
    return HStack(alignment: .bottom, spacing: 16) {
      ActionSelector(title: "Model", choices: catalog.map(\.id).filter { !$0.isEmpty }, selection: Binding(
        get: { options.wrappedValue.model },
        set: { model in
          var next = options.wrappedValue
          next.model = model
          if let effort = next.effort, !efforts(for: model).contains(effort) { next.effort = nil }
          options.wrappedValue = next
        }),
        allowsCustomValue: true) { EmptyView() }
        .disabled(provider == nil)
      ActionSelector(title: "Effort", choices: levels.map(effortLabel), selection: Binding(
        get: { options.effort.wrappedValue.map(effortLabel) ?? "" },
        set: { value in options.effort.wrappedValue = levels.first { effortLabel($0) == value } }
      )) { EmptyView() }
        .frame(width: 125)
        .disabled(levels.isEmpty)
    }
    .task(id: provider) {
      guard let provider else { return }
      let models = await provider.loadModels()
      if !Task.isCancelled && !models.isEmpty { loadedCatalog = (provider, models) }
    }
  }

  private var shortcutRecorder: some View {
    let listening = monitor != nil
    let shape = RoundedRectangle(cornerRadius: 11)
    return HStack(spacing: 6) {
      Button {
        if listening { stop() } else { record() }
      } label: {
        HStack(spacing: 8) {
          if listening || draft.shortcut == nil {
            ZStack {
              if listening && !reduceMotion {
                Circle().fill(.red)
                  .phaseAnimator([false, true]) { halo, expanded in
                    halo.scaleEffect(expanded ? 1.12 : 0.76)
                      .opacity(expanded ? 0.07 : 0.19)
                  } animation: { _ in .easeInOut(duration: 0.85) }
              } else {
                Circle().fill(.red.opacity(0.10))
              }
              RoundedRectangle(cornerRadius: listening ? 2 : 5)
                .fill(.red).frame(width: 10, height: 10)
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
            Text(listening ? "Press shortcut…" : "Record shortcut")
              .contentTransition(.opacity)
          } else if let shortcut = draft.shortcut {
            ShortcutKeycaps(shortcut: shortcut).transition(.blurReplace)
          }
          Spacer(minLength: 0)
        }.frame(height: 41).contentShape(Rectangle())
      }
      .buttonStyle(.plain).buttonPointer()
      .accessibilityLabel(listening ? "Stop recording" : "Record shortcut")
      .accessibilityValue(listening ? "Listening" : draft.shortcut?.label ?? "Unassigned")
      .help(listening ? "Click to stop, or press Escape." : "Press a modified key or double-tap left Control.")
      if !listening && draft.shortcut != nil {
        Button {
          message = ""
          draft.shortcut = nil
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).buttonPointer().accessibilityLabel("Clear shortcut")
      }
    }
    .font(.rounded(13, .semibold)).padding(.horizontal, 10).frame(width: 215)
    .background(shape.fill(listening ? Color.red.opacity(0.045) : Color(nsColor: .quaternarySystemFill)))
    .overlay(shape.strokeBorder(listening ? Color.red.opacity(0.36) : .gray.opacity(0.22))
      .allowsHitTesting(false))
    .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: listening)
  }

  private func fieldLabel(_ title: String) -> some View {
    Text(title).font(.rounded(14)).foregroundStyle(.secondary)
  }

  private func fieldBackground(active: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: 11)
    return shape.fill(Color(nsColor: .quaternarySystemFill))
      .overlay(shape.strokeBorder(active ? Color.accentColor : .gray.opacity(0.22)))
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    app.recording = false
  }
  func record() {
    stop()
    app.recording = true
    message = ""
    var taps = ControlTaps()
    var firstTab: TimeInterval?
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
      let flags = event.modifierFlags.intersection(BindingKey.mask)
      if event.type == .keyDown, event.keyCode == BindingKey.doubleTab.code, flags.isEmpty {
        if !event.isARepeat {
          if let firstTab, event.timestamp - firstTab <= BindingKey.doubleTapInterval {
            draft.shortcut = .doubleTab
            stop()
          } else { firstTab = event.timestamp }
        }
        taps.reset()
        return nil
      }
      firstTab = nil
      if event.type == .flagsChanged {
        if flags.subtracting(.control).isEmpty
          && taps.update(
            code: event.keyCode, pressed: flags.contains(.control), time: event.timestamp)
        {
          draft.shortcut = .doubleControl
          message = ""
          stop()
        }
        return event
      }
      taps.reset()
      if event.keyCode == 53 {
        message = ""
        stop()
        return nil
      }
      guard !flags.intersection([.command, .option, .control]).isEmpty,
        let text = event.charactersIgnoringModifiers?.uppercased(), text.count == 1
      else { return nil }
      let prefix = [
        (NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
      ].compactMap { flags.contains($0.0) ? $0.1 : nil }.joined(separator: " ")
      draft.shortcut = BindingKey(
        code: event.keyCode, modifiers: flags.rawValue, label: prefix + " " + text)
      message = ""
      stop()
      return nil
    }
  }
}
