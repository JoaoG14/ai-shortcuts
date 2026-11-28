import SwiftUI

struct BindingKey: Codable, Equatable {
  var code: UInt16
  var modifiers: UInt
  var label: String
  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.code == rhs.code && lhs.modifiers == rhs.modifiers
  }
  static let doubleControl = Self(code: 59, modifiers: 0, label: "Left Control ×2")
  static let mask: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
  func matches(_ event: NSEvent) -> Bool {
    self != .doubleControl && code == event.keyCode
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
  var effort: ReasoningEffort?
}

enum ReasoningEffort: String, CaseIterable, Codable {
  case low, medium, high, xhigh, max

  var label: String { self == .xhigh ? "Extra high" : rawValue.capitalized }
}

struct TextAction: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var prompt: String
  var icon: String
  var tint: Int
  var shortcut: BindingKey?
  var replacesText = true
  var generation: [Provider: GenerationOptions] = [:]
  static var blank: Self { Self(name: "", prompt: "", icon: "sparkles", tint: 0, shortcut: nil) }
  static let colors: [Color] = [.blue, .green, .purple, .orange, .pink]
  var color: Color { Self.colors.indices.contains(tint) ? Self.colors[tint] : .blue }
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
  ]
}

extension TextAction {
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    prompt = try values.decode(String.self, forKey: .prompt)
    icon = try values.decode(String.self, forKey: .icon)
    tint = try values.decode(Int.self, forKey: .tint)
    shortcut = try values.decodeIfPresent(BindingKey.self, forKey: .shortcut)
    generation = try values.decodeIfPresent([Provider: GenerationOptions].self, forKey: .generation) ?? [:]
    if let preference = try values.decodeIfPresent(Bool.self, forKey: .replacesText) {
      replacesText = preference
    } else {
      enum LegacyKey: String, CodingKey { case output }
      let legacy = try decoder.container(keyedBy: LegacyKey.self)
      replacesText = try legacy.decodeIfPresent(String.self, forKey: .output) != "Todoist task"
    }
  }
}

final class Settings: ObservableObject {
  @Published var actions: [TextAction] {
    didSet {
      if let data = try? JSONEncoder().encode(actions) {
        UserDefaults.standard.set(data, forKey: "actions.v1")
      }
    }
  }
  @Published var provider: Provider? {
    didSet { UserDefaults.standard.set(provider?.rawValue, forKey: "provider") }
  }
  @Published var configured: Set<Provider> {
    didSet { UserDefaults.standard.set(configured.map(\.rawValue), forKey: "configured") }
  }
  @Published var onboarded: Bool {
    didSet { UserDefaults.standard.set(onboarded, forKey: "onboarded") }
  }
  init() {
    actions =
      UserDefaults.standard.data(forKey: "actions.v1").flatMap {
        try? JSONDecoder().decode([TextAction].self, from: $0)
      } ?? TextAction.defaults
    provider = UserDefaults.standard.string(forKey: "provider").flatMap(Provider.init)
    configured = Set(
      (UserDefaults.standard.stringArray(forKey: "configured") ?? []).compactMap(Provider.init))
    onboarded = UserDefaults.standard.bool(forKey: "onboarded")
  }
}
