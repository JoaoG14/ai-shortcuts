import XCTest

@testable import Ditto

final class DittoTests: XCTestCase {
  func testMoreProvidersStayBehindTheDisclosure() {
    XCTAssertEqual(Provider.featured, [.chatGPT, .claude, .gemini, .grok])
    XCTAssertEqual(Provider.more, [.deepSeek, .openCode, .qwen, .ollama, .copilot, .mistral])
    XCTAssertEqual(Set(Provider.featured + Provider.more), Set(Provider.allCases))
  }

  func testPanelCentersOverTheSelectionAndMovesBelowItAtTheTop() {
    let area = CGRect(x: 100, y: 100, width: 600, height: 400)
    let size = CGSize(width: 170, height: 32)
    let text = CGRect(x: 300, y: 200, width: 80, height: 18)
    XCTAssertEqual(SourceWindow.panelFrame(size: size, selection: text, current: area, visible: area),
      CGRect(x: 255, y: 226, width: 170, height: 32))
    XCTAssertEqual(SourceWindow.panelFrame(size: size, selection: text.offsetBy(dx: 0, dy: 278),
      current: area, visible: area), CGRect(x: 255, y: 438, width: 170, height: 32))
    XCTAssertEqual(SourceWindow.panelFrame(size: size, selection: nil, current: area, visible: area),
      CGRect(x: 315, y: 284, width: 170, height: 32))
  }

  func testPanelStaysInsideTheVisiblePartOfItsSourceWindow() throws {
    let window = CGRect(x: -300, y: 100, width: 700, height: 400)
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let size = CGSize(width: 110, height: 32)
    let frame = try XCTUnwrap(SourceWindow.panelFrame(size: size,
      selection: CGRect(x: -250, y: 540, width: 20, height: 18), current: window, visible: screen))
    XCTAssertEqual(frame, CGRect(x: 6, y: 462, width: 110, height: 32))
    XCTAssertNil(SourceWindow.panelFrame(size: size, selection: nil,
      current: window.offsetBy(dx: -1000, dy: 0), visible: screen))
  }

  func testMainWindowShrinksToSmallDisplaysButNotBelowItsMinimum() {
    let window = CGRect(x: 355, y: 200, width: 760, height: 680)
    let minimum = CGSize(width: 760, height: 540)
    // A 13-inch MacBook Air at its default and "Larger Text" scales, below the menu bar and Dock.
    XCTAssertNil(window.fitted(in: CGRect(x: 0, y: 62, width: 1470, height: 857), minimum: minimum))
    XCTAssertNil(window.fitted(in: CGRect(x: 0, y: 62, width: 1280, height: 733), minimum: minimum))
    // Its largest text scale leaves only 566 points of height.
    XCTAssertEqual(window.fitted(in: CGRect(x: 0, y: 62, width: 1024, height: 566), minimum: minimum),
      CGRect(x: 132, y: 62, width: 760, height: 566))
    XCTAssertEqual(window.fitted(in: CGRect(x: 0, y: 62, width: 1024, height: 500), minimum: minimum),
      CGRect(x: 132, y: 42, width: 760, height: 540))
    // A window widened on a large monitor shrinks to a smaller display's width too.
    XCTAssertEqual(CGRect(x: 0, y: 0, width: 1300, height: 820).fitted(
      in: CGRect(x: 0, y: 62, width: 1280, height: 733), minimum: minimum),
      CGRect(x: 0, y: 62, width: 1280, height: 733))
  }

  func testControlRequiresTwoShortLeftTaps() {
    var taps = ControlTaps()
    XCTAssertFalse(taps.update(code: 59, pressed: true, time: 0))
    XCTAssertFalse(taps.update(code: 59, pressed: false, time: 0.05))
    XCTAssertFalse(taps.update(code: 59, pressed: true, time: 0.16))
    XCTAssertTrue(taps.update(code: 59, pressed: false, time: 0.2))
    XCTAssertFalse(taps.update(code: 59, pressed: false, time: 0.21))
  }

  func testSlowRightOrInterruptedGestureDoesNotFire() {
    for invalid in ["slow", "right", "interrupted", "held"] {
      var taps = ControlTaps()
      _ = taps.update(code: 59, pressed: true, time: 0)
      _ = taps.update(code: 59, pressed: false, time: 0.05)
      if invalid == "interrupted" { taps.reset() }
      let code: UInt16 = invalid == "right" ? 62 : 59
      let down = invalid == "slow" ? 0.8 : 0.17
      _ = taps.update(code: code, pressed: true, time: down)
      XCTAssertFalse(
        taps.update(code: code, pressed: false, time: down + (invalid == "held" ? 1 : 0.05)),
        invalid)
    }
  }
  func testActionsRoundTripAndShortcutIdentity() throws {
    var actions = TextAction.defaults
    actions[0].generation[.chatGPT] = GenerationOptions(model: "gpt-6.2-sol", effort: "low")
    actions[0].input = .textAndWindow
    actions[1].result = .session
    actions[1].preferredProvider = .claude
    XCTAssertEqual(actions[1].provider(default: .chatGPT), .claude)
    for result in ActionResult.allCases {
      actions[0].result = result
      actions[0].preferredProvider = nil
      XCTAssertEqual(actions[0].provider(default: .chatGPT), .chatGPT)
      actions[0].preferredProvider = .grok
      XCTAssertEqual(actions[0].provider(default: .chatGPT), .grok)
    }
    actions[1].generation[.claude] = GenerationOptions(model: "sonnet", effort: "high")
    XCTAssertEqual(
      actions, try JSONDecoder().decode([TextAction].self, from: JSONEncoder().encode(actions)))
    XCTAssertEqual(BindingKey.chord(1, "S"), BindingKey.chord(1, "s"))
  }

  func testLegacyProviderOnlyAppliesToSavedSessions() throws {
    let encoded = try JSONEncoder().encode(TextAction.blank)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacy["sessionProvider"] = Provider.claude.rawValue
    for result in ActionResult.allCases {
      legacy["result"] = result.rawValue
      let action = try JSONDecoder().decode(TextAction.self, from: JSONSerialization.data(withJSONObject: legacy))
      XCTAssertEqual(action.provider(default: .chatGPT), result == .session ? .claude : .chatGPT)
    }
  }

  func testLegacyReplacementPreference() throws {
    var action = TextAction.defaults[0]
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(action)) as? [String: Any])
    legacy.removeValue(forKey: "result")
    legacy.removeValue(forKey: "generation")
    legacy.removeValue(forKey: "input")
    for (output, replacesText) in [("Replace text", true), ("Todoist task", false)] {
      legacy["output"] = output
      action.result = replacesText ? .replace : .copy
      let data = try JSONSerialization.data(withJSONObject: legacy)
      XCTAssertEqual(try JSONDecoder().decode(TextAction.self, from: data), action)
      var previousVersion = legacy
      previousVersion["showCopiedResult"] = true
      previousVersion["replacesText"] = replacesText
      previousVersion.removeValue(forKey: "output")
      let previousData = try JSONSerialization.data(withJSONObject: previousVersion)
      XCTAssertEqual(try JSONDecoder().decode(TextAction.self, from: previousData), action)
      XCTAssertEqual(try JSONDecoder().decode(TextAction.self, from: JSONEncoder().encode(action)), action)
    }
  }

  func testContinueWritingIsAddedOnceAndKeepsCustomBindings() throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let action = TextAction.continueWriting
    let fresh = Settings(preferences: preferences)
    XCTAssertEqual(fresh.actions.filter { $0.id == action.id }, [action])
    XCTAssertEqual(action.shortcut, .doubleTab)
    XCTAssertEqual(action.result, .insert)
    preferences.removePersistentDomain(forName: suite)
    var custom = TextAction.blank
    custom.shortcut = .doubleTab
    custom.result = .insert
    preferences.set(try JSONEncoder().encode([custom]), forKey: "actions.v1")
    let upgraded = Settings(preferences: preferences)
    XCTAssertEqual(upgraded.actions.first, custom)
    let installed = try XCTUnwrap(upgraded.actions.first { $0.id == action.id })
    XCTAssertNil(installed.shortcut)
    upgraded.actions.removeAll { $0.id == action.id }
    XCTAssertEqual(Settings(preferences: preferences).actions, upgraded.actions)
  }

  func testScreenAreaActionUpgradePreservesBindingsAndDeletion() throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let area = TextAction.transcribeScreenshot
    XCTAssertEqual(area.result, .copy)
    XCTAssertEqual(area.input, .screenArea)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(TextAction.blank)) as? [String: Any])
    legacy.removeValue(forKey: "input")
    legacy["includeScreenshot"] = true
    var custom = try JSONDecoder().decode(TextAction.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertEqual(custom.input, .textAndWindow)
    custom.shortcut = area.shortcut
    for result in ActionResult.allCases {
      custom.result = result
      XCTAssertTrue(custom.conflicts(with: area))
      XCTAssertTrue(area.conflicts(with: custom))
    }
    preferences.set(try JSONEncoder().encode([custom]), forKey: "actions.v1")
    let settings = Settings(preferences: preferences)
    XCTAssertEqual(settings.actions.first, custom)
    let added = try XCTUnwrap(settings.actions.first { $0.id == area.id })
    XCTAssertNil(added.shortcut)
    settings.actions.removeAll { $0.id == area.id }
    XCTAssertEqual(Settings(preferences: preferences).actions, settings.actions)
  }

  func testShortcutToastsDefaultOnAndPersistWhenDisabled() throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let settings = Settings(preferences: preferences)
    XCTAssertTrue(settings.showShortcutToasts)
    settings.showShortcutToasts = false
    XCTAssertFalse(Settings(preferences: preferences).showShortcutToasts)
  }

  func testDraggedActionLandsInTheNearestSlotAndOthersOpenAGap() {
    let stride: CGFloat = 71
    XCTAssertEqual(ActionReorder.destination(from: 1, translation: 30, stride: stride, count: 5), 1)
    XCTAssertEqual(ActionReorder.destination(from: 1, translation: 40, stride: stride, count: 5), 2)
    XCTAssertEqual(ActionReorder.destination(from: 1, translation: -60, stride: stride, count: 5), 0)
    XCTAssertEqual(ActionReorder.destination(from: 3, translation: 900, stride: stride, count: 5), 4)
    XCTAssertEqual(ActionReorder.destination(from: 3, translation: -900, stride: stride, count: 5), 0)
    XCTAssertEqual((0..<5).map { ActionReorder.shift(row: $0, from: 1, to: 3, stride: stride) },
                   [0, 0, -stride, -stride, 0])
    XCTAssertEqual((0..<5).map { ActionReorder.shift(row: $0, from: 3, to: 0, stride: stride) },
                   [stride, stride, stride, 0, 0])
    XCTAssertEqual(ActionReorder.clamp(translation: 100, index: 0, count: 3, stride: stride), 100)
    let pastEnd = ActionReorder.clamp(translation: 400, index: 0, count: 3, stride: stride)
    XCTAssertGreaterThan(pastEnd, 142)
    XCTAssertLessThan(pastEnd, 142 + 24)
    XCTAssertLessThan(ActionReorder.clamp(translation: -400, index: 0, count: 3, stride: stride), 0)
    XCTAssertGreaterThan(ActionReorder.clamp(translation: -400, index: 0, count: 3, stride: stride), -24)
  }

  func testReorderedActionsPersist() throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let settings = Settings(preferences: preferences)
    let ids = settings.actions.map(\.id)
    settings.actions.move(from: 0, to: 2)
    XCTAssertEqual(Settings(preferences: preferences).actions.map(\.id), [ids[1], ids[2], ids[0]] + ids.dropFirst(3))
    settings.actions.move(from: 2, to: 2)
    settings.actions.move(from: 0, to: 99)
    XCTAssertEqual(Settings(preferences: preferences).actions.map(\.id), [ids[1], ids[2], ids[0]] + ids.dropFirst(3))
  }

  func testShortcutConflictsOnlyWithinTheSameSelectionContext() {
    var first = TextAction.blank
    first.shortcut = .chord(1, "S")
    var second = TextAction.blank
    second.shortcut = first.shortcut
    for firstResult in ActionResult.allCases {
      for secondResult in ActionResult.allCases {
        first.result = firstResult
        second.result = secondResult
        let exclusive = firstResult == .computerUse || secondResult == .computerUse
        XCTAssertEqual(first.conflicts(with: second), exclusive || (firstResult == .insert) == (secondResult == .insert))
      }
    }
    XCTAssertFalse(first.conflicts(with: first))
    second.shortcut = nil
    XCTAssertFalse(first.conflicts(with: second))
  }

  func testInsertionUsesCaretAndKeepsExactWhitespace() throws {
    let value = "Previous paragraph.\nAsk 📝 why it works here.\nNext paragraph."
    let selection = (value as NSString).range(of: "📝 why")
    XCTAssertNil(CursorDraft(value: value, selection: selection))
    let caret = NSRange(location: NSMaxRange(selection), length: 0)
    let draft = try XCTUnwrap(CursorDraft(value: value, selection: caret))
    XCTAssertEqual(draft.before, "Ask 📝 why")
    XCTAssertEqual(draft.after, " it works here.")
    XCTAssertEqual(value[draft.insertionIndex...], " it works here.\nNext paragraph.")
    XCTAssertEqual(try CursorDraft.insertion(from: #"{"insertion":" exactly"}"#), " exactly")
    XCTAssertThrowsError(try CursorDraft.insertion(from: "invalid"))
    XCTAssertNil(CursorDraft(value: "\u{200B}", selection: .init(location: 0, length: 0)))
    XCTAssertNil(CursorDraft(value: "text", selection: .init(location: 8, length: 0)))
    XCTAssertNil(CursorDraft(value: "text", selection: .init(location: NSNotFound, length: Int.max)))
    let paragraphs = "Unrelated.\nA preceding thought.\n"
    XCTAssertEqual(CursorDraft(value: paragraphs, selection: .init(location: paragraphs.utf16.count, length: 0))?.before,
      "A preceding thought.\n")
  }

  func testTranslationIsAddedOnceAndPreservesAnExistingShortcut() throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    XCTAssertEqual(Settings(preferences: preferences).actions.first { $0.name == "Translate to English" }?.shortcut, .chord(17, "T"))
    preferences.removePersistentDomain(forName: suite)

    preferences.set(true, forKey: "addedTranscribeScreenshot")
    preferences.set(true, forKey: "addedContinueWriting")
    preferences.set(true, forKey: "addedOpenSession")
    var custom = TextAction.blank
    custom.name = "My action"
    custom.shortcut = .chord(17, "T")
    preferences.set(try JSONEncoder().encode([custom]), forKey: "actions.v1")

    let settings = Settings(preferences: preferences)
    XCTAssertEqual(settings.actions.first, custom)
    XCTAssertEqual(settings.actions.map(\.name), ["My action", "Translate to English"])
    XCTAssertNil(settings.actions.last?.shortcut)
    XCTAssertEqual(Settings(preferences: preferences).actions, settings.actions)

    settings.actions.removeLast()
    XCTAssertEqual(Settings(preferences: preferences).actions, [custom])
  }

  func testDefaultSessionFollowsProviderAndPreservesCustomActions() throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    var custom = TextAction.blank
    preferences.set(true, forKey: "addedTranscribeScreenshot")
    preferences.set(true, forKey: "addedContinueWriting")
    custom.name = "Open in Codex"
    custom.result = .session
    custom.preferredProvider = .chatGPT
    custom.shortcut = .chord(31, "O")
    preferences.set(try JSONEncoder().encode([custom]), forKey: "actions.v1")
    let settings = Settings(preferences: preferences)
    var action = try XCTUnwrap(settings.actions.last)
    XCTAssertEqual(action.id, TextAction.openSession.id)
    XCTAssertEqual(action.result, .session)
    XCTAssertNil(action.shortcut)
    XCTAssertNil(action.prompt)
    XCTAssertEqual(action.displayName(default: nil), "Open session")
    for provider in Provider.allCases {
      settings.provider = provider
      XCTAssertEqual(action.provider(default: settings.provider), provider)
      XCTAssertEqual(action.displayName(default: settings.provider), "Open in " + provider.sessionName)
    }
    action.name = "Ask a question"
    XCTAssertEqual(action.displayName(default: .chatGPT), action.name)
    XCTAssertEqual(settings.actions.first, custom)
    XCTAssertEqual(Settings(preferences: preferences).actions, settings.actions)
    settings.actions.removeLast()
    XCTAssertEqual(Settings(preferences: preferences).actions, settings.actions)
  }

  func testOptionalPromptAcceptsMissingNullAndLegacyValues() throws {
    let encoded = try JSONEncoder().encode(TextAction.blank)
    var data = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    XCTAssertNil(data["prompt"])
    for value: Any in [NSNull(), "", "  \n", "  Keep this formatting.\n"] {
      data["prompt"] = value
      let action = try JSONDecoder().decode(TextAction.self, from: JSONSerialization.data(withJSONObject: data))
      XCTAssertEqual(action.prompt, (value as? String)?.nonBlank)
    }
  }

  func testScreenshotInTerminalSessionIsAvailableUntilExit() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Session with space " + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tool = dir.appendingPathComponent("fixture")
    try """
      #!/bin/sh
      set -eu
      test "$1" = "--image"
      test "$(cat "$2")" = "sample image"
      test "$3" = "--"
      """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let launcher = try Provider.chatGPT.prepareSession(in: dir, executable: tool, instruction: nil,
      selection: "Draft", options: .init(), screenshot: .image(Data("sample image".utf8)))
    let process = Process()
    process.executableURL = launcher
    try process.run()
    process.waitUntilExit()
    XCTAssertEqual(process.terminationStatus, 0)
    XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(WindowScreenshot.filename).path))
  }

  func testClaudeImageInputAndStructuredCompletion() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tool = dir.appendingPathComponent("fixture")
    try """
      #!/bin/sh
      cat > "$(dirname "$0")/request"
      echo '{"type":"assistant"}'
      echo '{"type":"result","result":"Completed.","is_error":false}'
      """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let image = Data([1, 2, 3])
    let result = try await Provider.claude.generate(instruction: "Edit", selection: "Sample",
      screenshot: .image(image), using: tool)
    XCTAssertEqual(result, "Completed.")
    let data = try Data(contentsOf: dir.appendingPathComponent("request"))
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let message = try XCTUnwrap(object["message"] as? [String: Any])
    let blocks = try XCTUnwrap(message["content"] as? [[String: Any]])
    let source = try XCTUnwrap(blocks.first?["source"] as? [String: String])
    XCTAssertEqual(source["media_type"], "image/jpeg")
    XCTAssertEqual(source["data"], image.base64EncodedString())
    XCTAssertTrue((blocks.last?["text"] as? String)?.contains("Sample") == true)
  }

  func testScreenAreaUsesOnlyTheScreenshotAndKeepsIndentation() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tool = dir.appendingPathComponent("fixture")
    try """
      #!/bin/sh
      cat > "$(dirname "$0")/request"
      echo '    return 42'
      """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let result = try await Provider.ollama.generate(instruction: "Copy this code", selection: "",
      screenshot: .text("return 42"), using: tool)
    let input = try String(contentsOf: dir.appendingPathComponent("request"), encoding: .utf8)
    XCTAssertTrue(input.contains("Copy this code"))
    XCTAssertTrue(input.contains("return 42"))
    XCTAssertFalse(input.contains("Selected passage:"))
    XCTAssertEqual(result, "    return 42")
  }

  func testSessionLauncherPassesSelectionAsOneLiteralArgument() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Session ' " + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tool = dir.appendingPathComponent("fixture")
    try """
    #!/bin/sh
    printf '%s\\0' "$@" > received
    """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let selection = "one 'quoted' line, \"two\"\n$(printf nope)\n"
    for provider in Provider.allCases {
      let launcher = try provider.prepareSession(in: dir, executable: tool, instruction: "Explain",
        selection: selection, options: .init(model: "demo"))
      let process = Process()
      process.executableURL = launcher
      try process.run()
      process.waitUntilExit()
      XCTAssertEqual(process.terminationStatus, 0)
      let args = try String(contentsOf: dir.appendingPathComponent("received"), encoding: .utf8)
        .split(separator: "\0").map(String.init)
      let message = "Explain\n\nSelected passage:\n" + selection
      let expected: [String]
      switch provider {
      case .gemini, .qwen:
        expected = ["--model=demo", "--prompt-interactive", message]
      case .ollama:
        expected = ["run", "demo", "--nowordwrap", message]
      case .copilot:
        expected = ["--model=demo", "-i", message]
      case .openCode:
        expected = ["--model=demo", "--prompt", message]
      case .chatGPT, .claude, .grok, .deepSeek, .mistral:
        expected = ["--model=demo", "--", message]
      }
      XCTAssertEqual(args, expected, provider.rawValue)
      XCTAssertFalse(FileManager.default.fileExists(atPath: launcher.path))
      XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(".initial-message").path))
    }
    _ = try Provider.chatGPT.prepareSession(in: dir, executable: tool, instruction: nil,
      selection: selection, options: .init())
    XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(".initial-message"), encoding: .utf8), selection)
  }

  func testConnectUsesAccountStatusAndPropagatesFailedSignIn() async throws {
    let tool = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tool) }
    try """
    #!/bin/sh
    case "$*" in
      "login status") exit 0 ;;
      "auth status"|"login --oauth") exit 1 ;;
      "auth login") exit 0 ;;
      *) exit 2 ;;
    esac
    """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)

    let codexSignedIn = try await Provider.chatGPT.hasSession(using: tool)
    let claudeSignedIn = try await Provider.claude.hasSession(using: tool)
    XCTAssertTrue(codexSignedIn)
    XCTAssertFalse(claudeSignedIn)
    try await Provider.claude.signIn(using: tool)
    do {
      try await Provider.grok.signIn(using: tool)
      XCTFail("A failed login must not connect the account.")
    } catch is DittoError {}
  }

  func testGeminiEffortUsesTheSelectedModelConfiguration() async throws {
    let tool = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tool) }
    try "#!/bin/sh\ncat .gemini/settings.json\n".write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    for model in ["gemini-3-pro-preview", "gemini-2.5-pro"] {
      let reply = try await Provider.gemini.generate(instruction: "test", selection: "test",
        options: GenerationOptions(model: model, effort: "high"), using: tool)
      XCTAssertTrue(reply.contains(model))
      XCTAssertTrue(reply.contains(model.hasPrefix("gemini-2.5") ? "24576" : "HIGH"))
    }
    XCTAssertEqual(Provider.geminiChoice("gemini-3-pro-preview").efforts, ["low", "high"])
    XCTAssertTrue(Provider.geminiChoice("auto").efforts.isEmpty)
  }

  func testProviderProcessReceivesLiteralTextAndCleansUp() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tool = dir.appendingPathComponent("fixture")
    try """
    #!/bin/sh
    pwd > "$(dirname "$0")/working"
    printf '%s\\n' "$@" > "$(dirname "$0")/arguments"
    emit_next() {
      flag=$1
      shift
      while [ "$#" -gt 1 ]; do
        if [ "$1" = "$flag" ]; then
          printf '%s' "$2"
          return 0
        fi
        shift
      done
      return 1
    }
    if printf '%s\\n' "$@" | grep -qx -- '-o'; then
      while [ "$1" != "-o" ]; do shift; done
      cat > "$2"
    elif printf '%s\\n' "$@" | grep -qx -- '--prompt-file'; then
      while [ "$1" != "--prompt-file" ]; do shift; done
      cat "$2"
    elif emit_next --prompt "$@"; then
      :
    elif [ "$1" = "-p" ] && [ -n "${2-}" ] && [ "${2#-}" = "$2" ]; then
      printf '%s' "$2"
    else
      cat
    fi
    """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let input = "a\n$(echo unsafe); 'quoted' 👋"
    for provider in Provider.allCases {
      let result = try await provider.generate(instruction: "polish", selection: input, using: tool)
      XCTAssertTrue(result.hasSuffix(input))
      let withoutPrompt = try await provider.generate(instruction: nil, selection: input, using: tool)
      XCTAssertTrue(withoutPrompt.hasSuffix(input))
      XCTAssertFalse(withoutPrompt.contains("Editing instruction:"))
      XCTAssertFalse(withoutPrompt.contains("Selected passage:"))
      let argumentsFile = dir.appendingPathComponent("arguments")
      let defaults = try String(contentsOf: argumentsFile, encoding: .utf8)
      XCTAssertFalse(defaults.contains("--model"))
      XCTAssertFalse(defaults.contains("effort"))

      let options = GenerationOptions(model: " custom-model ", effort: "high")
      _ = try await provider.generate(
        instruction: "polish", selection: input, options: options, using: tool)
      let arguments = try String(contentsOf: argumentsFile, encoding: .utf8)
      if provider == .ollama {
        XCTAssertTrue(arguments.contains("run\ncustom-model\n"), provider.rawValue)
        XCTAssertFalse(arguments.contains("--model"), provider.rawValue)
      } else {
        XCTAssertTrue(arguments.contains("--model=custom-model\n"), provider.rawValue)
      }
      switch provider {
      case .chatGPT: XCTAssertTrue(arguments.contains("-c\nmodel_reasoning_effort=high\n"))
      case .claude, .grok: XCTAssertTrue(arguments.contains("--effort\nhigh\n"))
      case .copilot: XCTAssertTrue(arguments.contains("--reasoning-effort\nhigh\n"))
      case .mistral: XCTAssertTrue(arguments.contains("--thinking\nhigh\n"))
      case .ollama: XCTAssertTrue(arguments.contains("--think=high\n"))
      case .gemini, .qwen, .deepSeek, .openCode: XCTAssertFalse(arguments.contains("effort"))
      }
      let work = try String(contentsOf: dir.appendingPathComponent("working"), encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      XCTAssertFalse(FileManager.default.fileExists(atPath: work))
    }
  }
}
