import Foundation

/// One private MCP session keeps element tokens alive for one shortcut. The provider
/// never gets access to the connection, process IDs, or arbitrary driver methods.
final class CuaDriver {
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private let pid: pid_t
  private let window: Int
  private let bundleID: String?
  private var nextID = 0

  init(executable: URL, pid: pid_t, window: Int, bundleID: String? = nil) {
    self.bundleID = bundleID
    self.pid = pid
    self.window = window
    process.executableURL = executable
    process.arguments = ["mcp", "--direct", "--embedded"]
    process.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
      "DO_NOT_TRACK": "1", "CUA_DRIVER_RS_UPDATE_CHECK": "0"]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
  }

  func start() async throws {
    try Task.checkCancellation()
    try process.run()
    _ = try await request("initialize", [
      "protocolVersion": "2025-03-26", "capabilities": [:],
      "clientInfo": ["name": "AI Shortcuts", "version": "1"],
    ])
    try send(["jsonrpc": "2.0", "method": "notifications/initialized", "params": [:]])
  }

  func stop() {
    try? input.fileHandleForWriting.close()
    if process.isRunning { process.terminate() }
  }

  func snapshot() async throws -> ComputerWindow {
    let result = try await call("get_window_state", [
      "include_screenshot": false, "tree_format": "elements", "max_elements": 1000,
    ])
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let data = try JSONSerialization.data(withJSONObject: result)
    guard let state = try? decoder.decode(ComputerWindow.self, from: data),
      state.pid == pid, state.windowId == window else {
      throw DittoError("Couldn’t read the original window. Try again.")
    }
    return state
  }

  func perform(_ edit: ComputerStep, on element: ComputerWindow.Element) async throws {
    let target = element.elementToken
    switch edit.action {
    case .write:
      guard let text = edit.text else { throw DittoError("Missing text for this field.") }
      // WebKit may apply AXValue to the focused field instead. Arc reliably
      // sets the requested element and can reject background key events.
      if element.inWebContent == true && bundleID != "company.thebrowser.Browser" {
        _ = try await call("type_text", ["element_token": target, "text": text, "delivery_mode": "background"])
      } else {
        _ = try await call("set_value", ["element_token": target, "value": text])
      }
    case .click:
      _ = try await call("click", ["element_token": target, "delivery_mode": "background"])
    case .scrollUp, .scrollDown:
      _ = try await call("scroll", ["element_token": target, "delivery_mode": "background",
        "direction": edit.action == .scrollDown ? "down" : "up", "amount": 5])
    case .done, .stop:
      break
    }
  }

  private func call(_ name: String, _ arguments: [String: Any]) async throws -> [String: Any] {
    var args = arguments
    args["pid"] = pid
    args["window_id"] = window
    let response = try await request("tools/call", ["name": name, "arguments": args])
    guard response["isError"] as? Bool != true, let body = response["structuredContent"] as? [String: Any],
      body["effect"] as? String != "failed" else {
      throw DittoError("Cua Driver couldn’t use this control. Check the window and Accessibility access.")
    }
    return body
  }

  private func send(_ packet: [String: Any]) throws {
    try Task.checkCancellation()
    let data = try JSONSerialization.data(withJSONObject: packet)
    try input.fileHandleForWriting.write(contentsOf: data + Data([10]))
  }

  private func request(_ method: String, _ parameters: [String: Any]) async throws -> [String: Any] {
    nextID += 1
    let timeout = Task { [process] in
      try await Task.sleep(for: .seconds(15))
      if process.isRunning { process.terminate() }
    }
    defer { timeout.cancel() }
    return try await withTaskCancellationHandler {
      try send(["jsonrpc": "2.0", "id": nextID, "method": method, "params": parameters])
      for try await line in output.fileHandleForReading.bytes.lines {
        try Task.checkCancellation()
        guard let packet = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
          packet["id"] as? Int == nextID else { continue }
        guard let result = packet["result"] as? [String: Any] else { break }
        return result
      }
      throw DittoError("Cua Driver stopped responding. Try the shortcut again.")
    } onCancel: { [process] in
      if process.isRunning { process.terminate() }
    }
  }
}
