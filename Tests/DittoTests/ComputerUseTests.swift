import XCTest

@testable import Ditto

final class ComputerUseTests: XCTestCase {
  @MainActor func testComputerUseRequiresOptInAndAnExplicitInstall() async throws {
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appending(path: suite)
    let driver = DriverInstallation(root: root)
    let setup = ComputerUseSetup(preferences: preferences, driver: driver)
    XCTAssertEqual(setup.state, .off)
    setup.install()
    XCTAssertEqual(setup.state, .off)
    XCTAssertFalse(ActionResult.available(computerUseReady: setup.ready).contains(.computerUse))
    setup.setEnabled(true)
    XCTAssertEqual(setup.state, .missing)
    XCTAssertFalse(setup.ready)
    XCTAssertEqual(ComputerUseSetup(preferences: preferences, driver: driver).state, .missing)
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    setup.setEnabled(false)
    XCTAssertEqual(ComputerUseSetup(preferences: preferences, driver: driver).state, .off)
    do {
      _ = try await setup.executable()
      XCTFail("A disabled shortcut must never start the driver.")
    } catch { XCTAssertTrue(error is DittoError) }
    XCTAssertTrue(ActionResult.available(computerUseReady: true).contains(.computerUse))
  }

  func testRejectsUntrustedDriverArchiveBeforeExtraction() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let archive = root.appending(path: "download.tar.gz")
    try Data("unexpected content".utf8).write(to: archive)
    let driver = DriverInstallation(root: root)
    do {
      try await driver.install(archive: archive)
      XCTFail("Expected the download check to fail.")
    } catch { XCTAssertTrue(error.localizedDescription.contains("download check")) }
    XCTAssertFalse(driver.installed)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["download.tar.gz"])
  }

  func testLegacyFormBecomesOneComputerUseAction() throws {
    var saved = TextAction.blank
    saved.name = "Studio"
    saved.shortcut = .chord(3, "F")
    saved.prompt = "Example Studio"
    saved.result = .computerUse
    let old = String(decoding: try JSONEncoder().encode(saved), as: UTF8.self)
      .replacingOccurrences(of: "computerUse", with: "fillForm")
    let action = try JSONDecoder().decode(TextAction.self, from: Data(old.utf8))
    XCTAssertEqual(action.id, saved.id)
    XCTAssertEqual(action.shortcut, saved.shortcut)
    XCTAssertEqual(action.result, .computerUse)
    XCTAssertFalse(action.needsSelectionContext)
    XCTAssertTrue(try XCTUnwrap(action.prompt).hasSuffix("Example Studio"))
    XCTAssertTrue(try XCTUnwrap(action.prompt).contains("Do not submit"))
    XCTAssertEqual(try JSONDecoder().decode(TextAction.self, from: JSONEncoder().encode(action)), action)
  }

  private func window(_ value: String = "") throws -> ComputerWindow {
    let fixture = """
      {"pid":1,"window_id":2,"elements":[
        {"element_index":0,"element_token":"s:0","role":"AXWindow","label":"Other tabs"},
        {"element_index":1,"element_token":"s:1","role":"AXWebArea","label":"Test form"},
        {"element_index":2,"element_token":"s:2","parent_index":1,"role":"AXTextField","label":"Name","value":"\(value)","in_web_content":true},
        {"element_index":3,"element_token":"s:3","parent_index":1,"role":"AXTextField","subrole":"AXSecureTextField","value":"hidden"},
        {"element_index":4,"element_token":"s:4","parent_index":3,"role":"AXStaticText","value":"protected-child"},
        {"element_index":5,"element_token":"s:5","parent_index":1,"role":"AXButton","label":"Show details","actions":["AXPress"]},
        {"element_index":6,"element_token":"s:6","parent_index":1,"role":"AXTextField","enabled":false},
        {"element_index":7,"element_token":"s:7","role":"AXMenuBarItem","label":"Apple"}
      ]}
      """
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(ComputerWindow.self, from: Data(fixture.utf8))
  }

  func testProtectedFieldsAndBrowserChromeStayOutOfProviderContextAndTargets() throws {
    let snapshot = try window()
    let prompt = try snapshot.prompt(task: "Fill the form", history: [])
    XCTAssertTrue(prompt.contains("Name"))
    for excluded in ["Other tabs", "Apple", "protected-child", "hidden", "s:2"] {
      XCTAssertFalse(prompt.contains(excluded), excluded)
    }
    for id in [0, 3, 4, 5, 6, 7, 99] {
      XCTAssertThrowsError(try ComputerStep(action: .write, element: id, text: "Test").target(in: snapshot))
    }
    let write = ComputerStep(action: .write, element: 2, text: "Test")
    let target = try write.target(in: snapshot)
    XCTAssertEqual(target.elementToken, "s:2")
    XCTAssertThrowsError(try write.target(in: window("User edit")))
    XCTAssertFalse(target.matches(try window("User edit").elements[2]))
    XCTAssertEqual(try ComputerStep(action: .click, element: 5, text: nil).target(in: snapshot).name, "Show details")
  }

  func testRejectsArbitraryToolsAndAmbiguousBatches() throws {
    for unsafe in [
      "[]", #"[{"action":"run_command"}]"#, #"[{"action":"done"},{"action":"click","element":5}]"#,
      #"[{"action":"write","element":2,"text":"One"},{"action":"write","element":2,"text":"Two"}]"#,
    ] {
      XCTAssertThrowsError(try ComputerStep.parse(unsafe))
    }
    XCTAssertEqual(try ComputerStep.parse(#"[{"action":"write","element":2,"text":"One"},{"action":"write","element":4,"text":"Two"}]"#).count, 2)
  }
}
