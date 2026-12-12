import SwiftUI

struct BindingKey: Codable, Equatable {
  var code: UInt16
  var modifiers: UInt
  var label: String
  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.code == rhs.code && lhs.modifiers == rhs.modifiers
  }
  static let doubleControl = Self(code: 59, modifiers: 0, label: "Left Control ×2")
  static let doubleTab = Self(code: 48, modifiers: 0, label: "Tab ×2")
  static let doubleTapInterval: TimeInterval = 0.28
  static let mask: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
  func matches(_ event: NSEvent) -> Bool {
    self != .doubleControl && self != .doubleTab && code == event.keyCode
      && modifiers == event.modifierFlags.intersection(Self.mask).rawValue
  }
  static func chord(_ code: UInt16, _ key: String) -> Self {
    .init(
      code: code, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue,
      label: "⌃ ⌥ " + key)
  }
}

struct ControlTaps {
  private var start: TimeInterval?
  private var previous: TimeInterval?
  mutating func reset() {
    start = nil
    previous = nil
  }
  mutating func update(code: UInt16, pressed: Bool, time: TimeInterval) -> Bool {
    guard code == 59 else {
      reset()
      return false
    }
    if pressed {
      start = time
      return false
    }
    guard let down = start, time - down < 0.38 else {
      reset()
      return false
    }
    start = nil
    if let previous, down - previous < 0.38 {
      reset()
      return true
    }
    previous = time
    return false
  }
}

struct GenerationOptions: Codable, Equatable {
  var model = ""
  var effort: String?
}

enum ActionResult: String, CaseIterable, Codable {
  case replace, copy, insert, session, computerUse

  static func available(computerUseReady: Bool) -> [Self] {
    allCases.filter { computerUseReady || $0 != .computerUse }
  }

  var label: String {
    switch self {
    case .replace: "Replace text"
    case .insert: "Insert at cursor"
    case .copy: "Copy result"
    case .session: "Open session"
    case .computerUse: "Computer use"
    }
  }

  var symbol: String {
    switch self {
    case .replace: "arrow.left.arrow.right"
    case .insert: "text.cursor"
    case .copy: "doc.on.doc"
    case .session: "terminal"
    case .computerUse: "cursorarrow.click"
    }
  }
}

extension String {
  var nonBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}

enum ActionTint: Int, CaseIterable {
  // These raw values are stored in actions.v1.
  case blue = 0, green = 1, purple = 2, orange = 3, pink = 4, red = 5, yellow = 6, teal = 7

  static let pickerOrder: [Self] = [.red, .orange, .yellow, .green, .teal, .blue, .purple, .pink]

  var color: Color {
    switch self {
    case .blue: .blue
    case .green: .green
    case .purple: .purple
    case .orange: .orange
    case .pink: .pink
    case .red: .red
    case .yellow: .yellow
    case .teal: .teal
    }
  }
}

enum ActionInput: String, Codable {
  case text, textAndWindow, screenArea
}

struct TextAction: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var prompt: String?
  var icon: String
  var tint: Int
  var shortcut: BindingKey?
  var result: ActionResult = .replace
  var input: ActionInput = .text
  var preferredProvider: Provider?

  var needsSelectionContext: Bool { input != .screenArea && result != .computerUse }

  func conflicts(with other: Self) -> Bool {
    guard id != other.id, let shortcut, other.shortcut == shortcut else { return false }
    if !needsSelectionContext || !other.needsSelectionContext { return true }
    return (result == .insert) == (other.result == .insert)
  }

  func provider(default defaultProvider: Provider?) -> Provider? {
    preferredProvider ?? defaultProvider
  }

  func displayName(default defaultProvider: Provider?) -> String {
    guard id == Self.openSession.id, result == .session, name == Self.openSession.name,
      let provider = provider(default: defaultProvider) else { return name }
    return "Open in \(provider.sessionName)"
  }

  var generation: [Provider: GenerationOptions] = [:]
  static var blank: Self { Self(name: "", prompt: nil, icon: "sparkles", tint: 0, shortcut: nil) }
  var actionTint: ActionTint { ActionTint(rawValue: tint) ?? .blue }
  var color: Color { actionTint.color }
  static let translateToEnglish = Self(
    name: "Translate to English",
    prompt: "Translate the selected text into English. Preserve its meaning, tone, and formatting. Leave text that is already in English unchanged.",
    icon: "globe", tint: 0, shortcut: .chord(17, "T"))

  static let transcribeScreenshot = Self(
    id: UUID(uuidString: "718AF23A-45BF-41A4-A563-72858F22F87D")!,
    name: "Transcribe screenshot",
    prompt: "Transcribe the visible text exactly in reading order. Preserve the original language, spelling, line breaks, and indentation. Return only the transcription.",
    icon: "viewfinder", tint: 7, shortcut: .init(code: 21,
      modifiers: NSEvent.ModifierFlags([.option, .shift]).rawValue, label: "⌥ ⇧ 4"),
    result: .copy, input: .screenArea)

  static let continueWriting = Self(
    id: UUID(uuidString: "DCEF54D5-5A92-46B3-84DF-D52B30C7FF51")!,
    name: "Continue writing",
    prompt: CursorDraft.defaultInstruction,
    icon: "pencil.line", tint: 7, shortcut: .doubleTab, result: .insert)

  static let openSession = Self(
    id: UUID(uuidString: "DEC80FC0-34BD-48B1-BD19-B0C8AB35ED41")!,
    name: "Open session", icon: "terminal", tint: 2, shortcut: .chord(31, "O"), result: .session)

  static let defaults: [Self] = [
    .init(
      name: "Polish", prompt: "Polish the writing. Keep the author's language, meaning and voice.",
      icon: "sparkle", tint: 0, shortcut: .doubleControl),
    .init(
      name: "Fix spelling", prompt: "Correct only spelling and typos. Preserve everything else.",
      icon: "textformat.abc", tint: 1, shortcut: .chord(1, "S")),
    .init(
      name: "Expand",
      prompt:
        "Expand the selected text while preserving its meaning and language. Do not invent facts.",
      icon: "arrow.up.left.and.arrow.down.right", tint: 2, shortcut: .chord(14, "E")),
    .init(
      name: "Simplify", prompt: "Simplify the writing while preserving meaning and language.",
      icon: "text.alignleft", tint: 3, shortcut: .chord(38, "J")),
    .init(
      name: "Take action",
      prompt: "Carry out the writing task described in the selection. Return a useful draft.",
      icon: "bolt.fill", tint: 4, shortcut: .chord(0, "A")),
    translateToEnglish, openSession, continueWriting, transcribeScreenshot,
  ]
}

extension TextAction {
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    prompt = try values.decodeIfPresent(String.self, forKey: .prompt)?.nonBlank
    icon = try values.decode(String.self, forKey: .icon)
    tint = try values.decode(Int.self, forKey: .tint)
    shortcut = try values.decodeIfPresent(BindingKey.self, forKey: .shortcut)
    generation = try values.decodeIfPresent([Provider: GenerationOptions].self, forKey: .generation) ?? [:]
    enum LegacyKey: String, CodingKey { case replacesText, output, sessionProvider, includeScreenshot }
    let legacy = try decoder.container(keyedBy: LegacyKey.self)
    if try values.decodeIfPresent(String.self, forKey: .result) == "fillForm" {
      result = .computerUse
      if let details = prompt {
        prompt = "Fill in empty fields on this form with the details below. Skip unknown fields. Do not submit.\n\n" + details
      }
    } else if let saved = try values.decodeIfPresent(ActionResult.self, forKey: .result) {
      result = saved
    } else {
      let replace = try legacy.decodeIfPresent(Bool.self, forKey: .replacesText)
        ?? (legacy.decodeIfPresent(String.self, forKey: .output) != "Todoist task")
      result = replace ? .replace : .copy
    }
    input = try values.decodeIfPresent(ActionInput.self, forKey: .input)
      ?? (legacy.decodeIfPresent(Bool.self, forKey: .includeScreenshot) == true ? .textAndWindow : .text)
    preferredProvider = try values.decodeIfPresent(Provider.self, forKey: .preferredProvider)
    if preferredProvider == nil && result == .session {
      preferredProvider = try legacy.decodeIfPresent(Provider.self, forKey: .sessionProvider)
    }
  }
}

final class Settings: ObservableObject {
  private let preferences: UserDefaults

  @Published var actions: [TextAction] {
    didSet {
      if let data = try? JSONEncoder().encode(actions) {
        preferences.set(data, forKey: "actions.v1")
      }
    }
  }
  @Published var terminal: SessionTerminal {
    didSet { preferences.set(terminal.rawValue, forKey: "terminal") }
  }
  @Published var provider: Provider? {
    didSet { preferences.set(provider?.rawValue, forKey: "provider") }
  }
  @Published var configured: Set<Provider> {
    didSet { preferences.set(configured.map(\.rawValue), forKey: "configured") }
  }
  @Published var showShortcutToasts: Bool {
    didSet { preferences.set(showShortcutToasts, forKey: "showShortcutToasts") }
  }
  @Published var onboarded: Bool {
    didSet { preferences.set(onboarded, forKey: "onboarded") }
  }
  init(preferences: UserDefaults = .standard) {
    self.preferences = preferences
    terminal = preferences.string(forKey: "terminal").flatMap(SessionTerminal.init(rawValue:)) ?? .terminal
    var savedActions =
      preferences.data(forKey: "actions.v1").flatMap {
        try? JSONDecoder().decode([TextAction].self, from: $0)
      } ?? TextAction.defaults
    let additions = [(TextAction.translateToEnglish, "addedTranslateToEnglish"),
                     (TextAction.openSession, "addedOpenSession"),
                     (TextAction.continueWriting, "addedContinueWriting"),
                     (TextAction.transcribeScreenshot, "addedTranscribeScreenshot")]
    for (action, key) in additions where !preferences.bool(forKey: key) {
      let alreadyAdded = savedActions.contains { existing in
        existing.id == action.id || (action.id == TextAction.translateToEnglish.id
          && existing.name.caseInsensitiveCompare(action.name) == .orderedSame)
      }
      if !alreadyAdded {
        var addition = action
        if savedActions.contains(where: { addition.conflicts(with: $0) }) { addition.shortcut = nil }
        savedActions.append(addition)
      }
      if let data = try? JSONEncoder().encode(savedActions) {
        preferences.set(data, forKey: "actions.v1")
        preferences.set(true, forKey: key)
      }
    }
    actions = savedActions
    provider = preferences.string(forKey: "provider").flatMap(Provider.init)
    configured = Set(
      (preferences.stringArray(forKey: "configured") ?? []).compactMap(Provider.init))
    showShortcutToasts = preferences.object(forKey: "showShortcutToasts") as? Bool ?? true
    onboarded = preferences.bool(forKey: "onboarded")
  }
}
