import XCTest

@testable import Ditto

final class DittoTests: XCTestCase {
  func testPanelStaysInsideTheVisiblePartOfItsSourceWindow() throws {
    let window = CGRect(x: -300, y: 100, width: 700, height: 400)
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let size = CGSize(width: 110, height: 32)
    let frame = try XCTUnwrap(SourceWindow.panelFrame(size: size,
      anchor: CGPoint(x: -240, y: 510), current: window, visible: screen))
    XCTAssertEqual(frame, CGRect(x: 6, y: 462, width: 110, height: 32))
    XCTAssertNil(SourceWindow.panelFrame(size: size, anchor: .zero,
      current: window.offsetBy(dx: -1000, dy: 0), visible: screen))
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
    actions[0].generation[.chatGPT] = GenerationOptions(model: "gpt-6.2-sol", effort: .low)
    actions[1].generation[.claude] = GenerationOptions(model: "sonnet", effort: .high)
    XCTAssertEqual(
      actions, try JSONDecoder().decode([TextAction].self, from: JSONEncoder().encode(actions)))
    XCTAssertEqual(BindingKey.chord(1, "S"), BindingKey.chord(1, "s"))
  }

  func testLegacyReplacementPreference() throws {
    var action = TextAction.defaults[0]
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(action)) as? [String: Any])
    legacy.removeValue(forKey: "replacesText")
    legacy.removeValue(forKey: "generation")
    for (output, replacesText) in [("Replace text", true), ("Todoist task", false)] {
      legacy["output"] = output
      action.replacesText = replacesText
      let data = try JSONSerialization.data(withJSONObject: legacy)
      XCTAssertEqual(try JSONDecoder().decode(TextAction.self, from: data), action)
      XCTAssertEqual(try JSONDecoder().decode(TextAction.self, from: JSONEncoder().encode(action)), action)
    }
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

  func testProviderProcessReceivesLiteralTextAndCleansUp() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let tool = dir.appendingPathComponent("fixture")
    try """
    #!/bin/sh
    pwd > "$(dirname "$0")/working"
    printf '%s\\n' "$@" > "$(dirname "$0")/arguments"
    case "$*" in
      *--output-last-message*|*" -o "*) while [ "$1" != "-o" ]; do shift; done; cat > "$2" ;;
      *--prompt-file*) while [ "$1" != "--prompt-file" ]; do shift; done; cat "$2" ;;
      *) cat ;;
    esac
    """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    let input = "a\n$(echo unsafe); 'quoted' 👋"
    for provider in Provider.allCases {
      let result = try await provider.generate(instruction: "polish", selection: input, using: tool)
      XCTAssertTrue(result.hasSuffix(input))
      let argumentsFile = dir.appendingPathComponent("arguments")
      let defaults = try String(contentsOf: argumentsFile, encoding: .utf8)
      XCTAssertFalse(defaults.contains("--model"))
      XCTAssertFalse(defaults.contains("effort"))

      let options = GenerationOptions(model: " custom-model ", effort: .high)
      _ = try await provider.generate(
        instruction: "polish", selection: input, options: options, using: tool)
      let arguments = try String(contentsOf: argumentsFile, encoding: .utf8)
      XCTAssertTrue(arguments.contains("--model=custom-model\n"))
      switch provider {
      case .chatGPT: XCTAssertTrue(arguments.contains("-c\nmodel_reasoning_effort=high\n"))
      case .claude, .grok: XCTAssertTrue(arguments.contains("--effort\nhigh\n"))
      case .gemini: XCTAssertFalse(arguments.contains("effort"))
      }
      let work = try String(contentsOf: dir.appendingPathComponent("working"), encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      XCTAssertFalse(FileManager.default.fileExists(atPath: work))
    }
  }
}
