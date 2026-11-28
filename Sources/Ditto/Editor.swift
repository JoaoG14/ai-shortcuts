import SwiftUI

struct EditorView: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Binding var draft: TextAction
  @Binding var message: String
  let onClose: () -> Void
  @State private var monitor: Any?
  @State private var deleting = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private enum Field { case name, prompt }
  @FocusState private var focusedField: Field?
  private var isExisting: Bool { settings.actions.contains { $0.id == draft.id } }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 7) {
          fieldLabel("Name")
          TextField("Action name", text: $draft.name)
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
        fieldLabel("Prompt")
        TextEditor(text: $draft.prompt).font(.system(size: 14))
          .focused($focusedField, equals: .prompt).accessibilityLabel("Prompt")
          .scrollIndicators(.never).scrollContentBackground(.hidden).padding(9)
          .background(fieldBackground(active: focusedField == .prompt))
      }

      if let provider = settings.provider {
        generationFields(for: provider)
      }

      HStack(spacing: 10) {
        Toggle("Replace selected text", isOn: $draft.replacesText).toggleStyle(.checkbox).buttonPointer()
        Spacer()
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
      }.frame(minHeight: 32)
      if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.red) }
    }
    .padding(.bottom, 24)
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
      if monitor != nil, (event.object as? NSWindow)?.delegate === app { stop() }
    }
    .onDisappear { stop() }
  }

  private func generationFields(for provider: Provider) -> some View {
    let options = Binding(
      get: { draft.generation[provider] ?? .init() },
      set: { draft.generation[provider] = $0 }
    )
    return HStack(alignment: .bottom, spacing: 16) {
      ActionSelector(title: "Model", choices: provider.suggestedModels, selection: options.model,
        allowsCustomValue: true) {
        ProviderMark(provider: provider).scaleEffect(0.75).frame(width: 26, height: 26)
      }
      if !provider.efforts.isEmpty {
        ActionSelector(title: "Effort", choices: provider.efforts.map(\.label), selection: Binding(
          get: { options.effort.wrappedValue?.label ?? "" },
          set: { value in options.effort.wrappedValue = provider.efforts.first { $0.label == value } }
        )) {
          Image(systemName: "gauge.with.dots.needle.50percent")
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.orange)
            .frame(width: 26, height: 26).background(.orange.opacity(0.13), in: Circle())
        }
        .frame(width: 215)
      }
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
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
      let flags = event.modifierFlags.intersection(BindingKey.mask)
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
