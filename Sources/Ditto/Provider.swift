import AppKit

struct DittoError: LocalizedError {
  var message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum Provider: String, CaseIterable, Codable, Identifiable {
  case chatGPT = "ChatGPT"
  case claude = "Claude"
  case gemini = "Gemini"
  case grok = "Grok"
  var id: Self { self }
  var tool: String { self == .chatGPT ? "codex" : rawValue.lowercased() }
  var installURL: URL {
    URL(
      string: [
        Self.chatGPT: "https://developers.openai.com/codex/cli/",
        .claude: "https://code.claude.com/docs/en/quickstart",
        .gemini: "https://geminicli.com/docs/get-started/",
        .grok: "https://docs.x.ai/build/overview",
      ][self]!)!
  }
  var loginArgs: [String] {
    switch self {
    case .chatGPT: return ["login"]
    case .grok: return ["login", "--oauth"]
    case .claude: return ["auth", "login"]
    case .gemini: return []
    }
  }
  static var searchPath: String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let nvm = home + "/.nvm/versions/node"
    let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? []
    return
      ([home + "/.local/bin", home + "/.grok/bin", "/opt/homebrew/bin", "/usr/local/bin"]
      + versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map {
        nvm + "/" + $0 + "/bin"
      }
      + [ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
  }
  var executable: URL? {
    Self.searchPath.split(separator: ":").map {
      URL(fileURLWithPath: String($0)).appendingPathComponent(tool)
    }
    .first { FileManager.default.isExecutableFile(atPath: $0.path) }
  }
  func hasSession(using executable: URL) async throws -> Bool {
    switch self {
    case .chatGPT:
      return try await runAccountCommand(["login", "status"], using: executable) == 0
    case .claude:
      return try await runAccountCommand(["auth", "status"], using: executable) == 0
    case .gemini, .grok:
      // These clients have no sign-in status command.
      _ = try await generate(instruction: "Respond only with OK.", selection: "Connection test",
        using: executable)
      return true
    }
  }

  func signIn(using executable: URL) async throws {
    guard try await runAccountCommand(loginArgs, using: executable) == 0 else {
      throw DittoError("Sign-in didn’t finish. Try again.")
    }
  }

  private func runAccountCommand(_ arguments: [String], using executable: URL) async throws -> Int32 {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = Self.searchPath
    process.environment = env
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try await run(process, timeout: arguments == loginArgs ? .seconds(300) : .seconds(15))
    return process.terminationStatus
  }

  // Gemini starts sign-in from its interactive terminal menu.
  @MainActor func openGeminiSignIn(using executable: URL, in terminal: SessionTerminal) async throws {
    func quote(_ value: String) -> String {
      "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    let script = FileManager.default.temporaryDirectory.appendingPathComponent(
      "AI-Shortcuts-login-\(UUID()).command")
    let body =
      "#!/bin/sh\nrm -f -- \"$0\"\nexport PATH=" + quote(Self.searchPath)
      + "\ncd \"$TMPDIR\" || exit 1\nexec "
      + quote(executable.path) + "\n"
    try body.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    do {
      try await terminal.open(script)
    } catch {
      try? FileManager.default.removeItem(at: script)
      throw error
    }
  }

  func modelArguments(for options: GenerationOptions, in dir: URL) throws -> [String] {
    var modelArguments: [String] = []
    let model = options.model.trimmingCharacters(in: .whitespacesAndNewlines)
    if !model.isEmpty { modelArguments.append("--model=" + model) }
    if let effort = options.effort, !effort.isEmpty {
      switch self {
      case .chatGPT: modelArguments += ["-c", "model_reasoning_effort=" + effort]
      case .claude, .grok: modelArguments += ["--effort", effort]
      case .gemini:
        if Self.geminiChoice(model).efforts.contains(effort) {
          // Gemini 2.5 accepts token budgets. Newer models take named thinking levels.
          let thinking: [String: Any]
          if model.hasPrefix("gemini-2.5-") {
            thinking = ["thinkingBudget": ["low": 1024, "medium": 8192, "high": 24576][effort]!]
          } else {
            thinking = ["thinkingLevel": effort.uppercased()]
          }
          let override: [String: Any] = ["match": ["model": model], "modelConfig": [
            "generateContentConfig": ["thinkingConfig": thinking]]]
          let folder = dir.appendingPathComponent(".gemini")
          try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
          try JSONSerialization.data(withJSONObject: ["modelConfigs": ["overrides": [override]]])
            .write(to: folder.appendingPathComponent("settings.json"))
        }
      }
    }

    return modelArguments
  }

  func generate(
    instruction: String?, selection: String, options: GenerationOptions = .init(),
    using command: URL? = nil
  ) async throws -> String {
    guard let executable = command ?? executable else {
      throw DittoError("Install \(tool) and sign in through Settings.")
    }
    let prompt = instruction?.nonBlank
    let request = prompt.map { "Editing instruction: \($0)\n\nSelected passage:\n\(selection)" } ?? selection
    let input = """
      You are AI Shortcuts, a text editor. Return only the requested text without commentary.
      Work only from the supplied passage. Do not use tools, browse, or perform external actions.
      \(request)
      """
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Ditto-\(UUID())")
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = dir.appendingPathComponent("input")
    try Data(input.utf8).write(to: source)
    let final = dir.appendingPathComponent("reply")
    let out = dir.appendingPathComponent("output")
    let err = dir.appendingPathComponent("error")
    try Data().write(to: out)
    try Data().write(to: err)
    let stdin = try FileHandle(forReadingFrom: source)
    let stdout = try FileHandle(forWritingTo: out)
    let stderr = try FileHandle(forWritingTo: err)
    defer {
      try? stdin.close()
      try? stdout.close()
      try? stderr.close()
    }
    let process = Process()
    process.executableURL = executable
    process.currentDirectoryURL = dir
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = Self.searchPath
    process.environment = env
    process.standardInput = stdin
    process.standardOutput = stdout
    process.standardError = stderr
    let modelArguments = try modelArguments(for: options, in: dir)

    switch self {
    case .chatGPT:
      process.arguments = [
        "-a", "never", "exec", "--ignore-user-config", "--disable", "shell_tool", "--disable",
        "unified_exec", "--ephemeral", "--sandbox", "read-only", "--skip-git-repo-check", "-o",
        final.path,
      ] + modelArguments + ["-"]
    case .claude:
      process.arguments = [
        "-p", "--tools", "", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
        "--setting-sources", "", "--no-session-persistence", "--output-format", "text",
      ] + modelArguments
    case .gemini:
      let policy = dir.appendingPathComponent("policy.toml")
      try "[[rule]]\ntoolName = \"*\"\ndecision = \"deny\"\npriority = 999\n".write(
        to: policy, atomically: true, encoding: .utf8)
      process.arguments = [
        "--policy", policy.path, "--extensions", "none", "--output-format", "text", "-p",
        prompt == nil ? "Respond to the supplied text." : "Edit the supplied passage.",
      ] + modelArguments
    case .grok:
      process.arguments = [
        "--tools", "", "--deny", "MCPTool", "--no-subagents", "--disable-web-search", "--max-turns",
        "1", "--permission-mode", "dontAsk", "--prompt-file", source.path,
      ] + modelArguments
    }
    try await run(process, timeout: .seconds(120))
    guard process.terminationStatus == 0 else {
      throw DittoError(
        "\(rawValue) could not finish (exit \(process.terminationStatus)). Check \(tool) sign-in, version and usage limits in Terminal."
      )
    }
    let reply = try String(contentsOf: self == .chatGPT ? final : out, encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !reply.isEmpty else { throw DittoError("\(rawValue) returned an empty response.") }
    return reply
  }

  func run(_ process: Process, timeout: Duration) async throws {
    try Task.checkCancellation()
    let (exit, signal) = AsyncStream<Void>.makeStream()
    process.terminationHandler = { _ in signal.finish() }
    try process.run()
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          for await _ in exit {}
          try Task.checkCancellation()
        }
        group.addTask {
          try await Task.sleep(for: timeout)
          throw DittoError("\(rawValue) timed out. Try again.")
        }
        defer { group.cancelAll() }
        try await group.next()
      }
    } catch {
      if process.isRunning { process.terminate() }
      throw error
    }
  }
}
