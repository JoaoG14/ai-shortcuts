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
  case deepSeek = "DeepSeek"
  case openCode = "OpenCode"
  case qwen = "Qwen"
  case ollama = "Ollama"
  case copilot = "Copilot"
  case mistral = "Mistral"
  var id: Self { self }
  /// The accounts shown before More providers is opened.
  static var featured: [Provider] { [.chatGPT, .claude, .gemini, .grok] }
  /// Popular CLIs kept behind More providers, including open-source ones and DeepSeek.
  static var more: [Provider] { [.deepSeek, .openCode, .qwen, .ollama, .copilot, .mistral] }
  var executableNames: [String] {
    switch self {
    case .chatGPT: ["codex"]
    case .mistral: ["vibe"]
    case .deepSeek: ["deepseek"]
    default: [rawValue.lowercased()]
    }
  }
  var tool: String { executableNames[0] }
  var installURL: URL {
    URL(
      string: [
        Self.chatGPT: "https://developers.openai.com/codex/cli/",
        .claude: "https://code.claude.com/docs/en/quickstart",
        .gemini: "https://geminicli.com/docs/get-started/",
        .grok: "https://docs.x.ai/build/overview",
        .deepSeek: "https://github.com/Hmbown/DeepSeek-TUI",
        .openCode: "https://opencode.ai/docs",
        .qwen: "https://github.com/QwenLM/qwen-code",
        .ollama: "https://ollama.com/download",
        .copilot: "https://github.com/github/copilot-cli",
        .mistral: "https://docs.mistral.ai/vibe/code/overview",
      ][self]!)!
  }
  var loginArgs: [String] {
    switch self {
    case .chatGPT: return ["login"]
    case .grok: return ["login", "--oauth"]
    case .claude, .openCode: return ["auth", "login"]
    case .deepSeek: return ["auth"]
    case .copilot: return ["login"]
    case .mistral: return ["--setup"]
    case .ollama: return ["list"]
    case .gemini, .qwen: return []
    }
  }
  /// Sign-in needs a real terminal, so it cannot run with a closed stdin.
  var opensSignInInTerminal: Bool {
    switch self {
    case .gemini, .deepSeek, .openCode, .qwen, .copilot, .mistral: true
    case .chatGPT, .claude, .grok, .ollama: false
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
    let directories = Self.searchPath.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
    for name in executableNames {
      if let match = directories.map({ $0.appendingPathComponent(name) })
        .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
        return match
      }
    }
    return nil
  }
  func hasSession(using executable: URL) async throws -> Bool {
    switch self {
    case .chatGPT:
      return try await runAccountCommand(["login", "status"], using: executable) == 0
    case .claude:
      return try await runAccountCommand(["auth", "status"], using: executable) == 0
    case .ollama:
      return try await runAccountCommand(["list"], using: executable) == 0
    case .openCode:
      let listed = try await accountResult(["auth", "list"], using: executable)
      guard listed.status == 0 else { return false }
      let text = listed.output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      return !text.isEmpty && text != "[]" && !text.contains("no credential") && !text.contains("not logged")
    case .deepSeek:
      if let key = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"], !key.isEmpty { return true }
      let config = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".deepseek/config.toml")
      guard let saved = try? String(contentsOf: config, encoding: .utf8) else { return false }
      return !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    case .gemini, .grok, .qwen, .copilot, .mistral:
      // These clients have no sign-in status command.
      _ = try await generate(instruction: "Respond only with OK.", selection: "Connection test",
        using: executable)
      return true
    }
  }

  func signIn(using executable: URL) async throws {
    guard try await runAccountCommand(loginArgs, using: executable) == 0 else {
      throw DittoError(
        self == .ollama
          ? "Open the Ollama app so its local models are available, then try again."
          : "Sign-in didn’t finish. Try again.")
    }
  }

  private func runAccountCommand(_ arguments: [String], using executable: URL) async throws -> Int32 {
    try await accountResult(arguments, using: executable, discardOutput: true).status
  }

  private func accountResult(
    _ arguments: [String], using executable: URL, discardOutput: Bool = false
  ) async throws -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = Self.searchPath
    process.environment = env
    process.standardInput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let capture = FileManager.default.temporaryDirectory.appendingPathComponent("Ditto-account-\(UUID())")
    var handle: FileHandle?
    if discardOutput {
      process.standardOutput = FileHandle.nullDevice
    } else {
      FileManager.default.createFile(atPath: capture.path, contents: nil)
      handle = try FileHandle(forWritingTo: capture)
      process.standardOutput = handle
    }
    let expectsLogin = arguments == loginArgs && !opensSignInInTerminal && self != .ollama
    defer {
      try? handle?.close()
      if !discardOutput { try? FileManager.default.removeItem(at: capture) }
    }
    try await run(process, timeout: expectsLogin ? .seconds(300) : .seconds(15))
    try? handle?.close()
    handle = nil
    let output = discardOutput ? "" : ((try? String(contentsOf: capture, encoding: .utf8)) ?? "")
    return (process.terminationStatus, output)
  }

  /// Opens the CLI in Terminal so the user can finish an interactive sign-in.
  @MainActor func openTerminalSignIn(using executable: URL, in terminal: SessionTerminal) async throws {
    func quote(_ value: String) -> String {
      "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    let script = FileManager.default.temporaryDirectory.appendingPathComponent(
      "AI-Shortcuts-login-\(UUID()).command")
    let command = ([executable.path] + loginArgs).map(quote).joined(separator: " ")
    let body =
      "#!/bin/sh\nrm -f -- \"$0\"\nexport PATH=" + quote(Self.searchPath)
      + "\ncd \"$TMPDIR\" || exit 1\nexec " + command + "\n"
    try body.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    do {
      try await terminal.open(script)
    } catch {
      try? FileManager.default.removeItem(at: script)
      throw error
    }
  }

  /// Flag placed immediately before the session message. Ollama takes the message as its prompt.
  var sessionPromptFlag: String? {
    switch self {
    case .gemini, .qwen: "--prompt-interactive"
    case .copilot: "-i"
    case .openCode: "--prompt"
    case .ollama: nil
    case .chatGPT, .claude, .grok, .deepSeek, .mistral: "--"
    }
  }

  func modelArguments(for options: GenerationOptions, in dir: URL) throws -> [String] {
    let model = options.model.trimmingCharacters(in: .whitespacesAndNewlines)
    if self == .ollama {
      var run = ["run", model.isEmpty ? "llama3.2" : model, "--nowordwrap"]
      if let effort = options.effort, !effort.isEmpty { run.append("--think=" + effort) }
      return run
    }
    var modelArguments: [String] = []
    if !model.isEmpty { modelArguments.append("--model=" + model) }
    if let effort = options.effort, !effort.isEmpty {
      switch self {
      case .chatGPT: modelArguments += ["-c", "model_reasoning_effort=" + effort]
      case .claude, .grok: modelArguments += ["--effort", effort]
      case .copilot: modelArguments += ["--reasoning-effort", effort]
      case .mistral: modelArguments += ["--thinking", effort]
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
      case .ollama, .deepSeek, .openCode, .qwen:
        break
      }
    }

    return modelArguments
  }

  func generate(
    instruction: String?, selection: String, options: GenerationOptions = .init(),
    screenshot: WindowScreenshot? = nil, using command: URL? = nil
  ) async throws -> String {
    guard let executable = command ?? executable else {
      throw DittoError("Install \(tool) and sign in through Settings.")
    }
    let prompt = instruction?.nonBlank
    let screenshotOnly = selection.isEmpty && screenshot != nil
    let request: String
    let editCommand: String
    if screenshotOnly {
      request = prompt ?? "Transcribe the visible text exactly."
      editCommand = "Follow the supplied screenshot instruction."
    } else if let prompt {
      request = "Editing instruction: \(prompt)\n\nSelected passage:\n\(selection)"
      editCommand = "Edit the supplied passage."
    } else {
      request = selection
      editCommand = "Respond to the supplied text."
    }
    let contextualRequest = screenshot?.addingContext(to: request) ?? request
    let input = """
      You are AI Shortcuts, a text editor. Return only the requested text without commentary.
      Work only from the supplied material. Do not use tools, browse, or perform external actions.
      \(contextualRequest)
      """
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Ditto-\(UUID())")
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = dir.appendingPathComponent("input")
    let image = screenshot?.imageData
    let imageFile = dir.appendingPathComponent(WindowScreenshot.filename)
    if let image, self == .claude {
      // Claude accepts image blocks through its newline-delimited JSON input.
      let blocks: [[String: Any]] = [
        ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]],
        ["type": "text", "text": input],
      ]
      let envelope: [String: Any] = ["type": "user", "message": ["role": "user", "content": blocks]]
      try (JSONSerialization.data(withJSONObject: envelope) + Data([10])).write(to: source)
    } else {
      try image?.write(to: imageFile)
      try Data(input.utf8).write(to: source)
    }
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

    let filePrompt = image == nil ? editCommand : editCommand + " Use @" + WindowScreenshot.filename + " as visual context."
    switch self {
    case .chatGPT:
      process.arguments = [
        "-a", "never", "exec", "--ignore-user-config", "--disable", "shell_tool", "--disable",
        "unified_exec", "--ephemeral", "--sandbox", "read-only", "--skip-git-repo-check", "-o",
        final.path,
      ] + modelArguments + (image == nil ? [] : ["--image", imageFile.path]) + ["-"]
    case .claude:
      process.arguments = [
        "-p", "--tools", "", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
        "--setting-sources", "", "--no-session-persistence",
      ] + (image == nil ? ["--output-format", "text"] : ["--input-format", "stream-json", "--output-format", "stream-json", "--verbose"]) + modelArguments
    case .gemini:
      let policy = dir.appendingPathComponent("policy.toml")
      try "[[rule]]\ntoolName = \"*\"\ndecision = \"deny\"\npriority = 999\n".write(
        to: policy, atomically: true, encoding: .utf8)
      process.arguments = [
        "--policy", policy.path, "--extensions", "none", "--output-format", "text", "-p",
        filePrompt,
      ] + modelArguments
    case .grok:
      process.arguments = [
        "--tools", "", "--deny", "MCPTool", "--no-subagents", "--disable-web-search", "--max-turns",
        "1", "--permission-mode", "dontAsk", "--prompt-file", source.path,
      ] + modelArguments
    case .deepSeek:
      process.arguments = ["-p", input] + modelArguments
      process.standardInput = FileHandle.nullDevice
    case .openCode:
      process.arguments = ["run", "--agent", "plan"] + modelArguments
        + (image == nil ? ["--prompt", input] : ["--file", imageFile.path, "--", input])
      process.standardInput = FileHandle.nullDevice
    case .qwen:
      process.arguments = [
        "--output-format", "text", "--max-tool-calls", "0", "-p",
        filePrompt,
      ] + modelArguments
    case .ollama:
      process.arguments = modelArguments
    case .copilot:
      process.arguments = ["-s"] + modelArguments + ["--prompt", input]
      process.standardInput = FileHandle.nullDevice
    case .mistral:
      process.arguments = ["--agent", "plan", "--max-turns", "1"] + modelArguments + ["--prompt", input]
      process.standardInput = FileHandle.nullDevice
    }
    try await run(process, timeout: .seconds(120))
    guard process.terminationStatus == 0 else {
      throw DittoError(
        "\(rawValue) could not finish (exit \(process.terminationStatus)). Check \(tool) sign-in, version and usage limits in Terminal."
      )
    }
    let trimming: CharacterSet = screenshotOnly ? .newlines : .whitespacesAndNewlines
    let output = try String(contentsOf: self == .chatGPT ? final : out, encoding: .utf8)
      .trimmingCharacters(in: trimming)
    let reply: String
    if self == .claude, image != nil {
      struct Event: Decodable { var type: String; var result: String?; var is_error: Bool? }
      let event = output.split(separator: "\n").reversed().lazy.compactMap {
        try? JSONDecoder().decode(Event.self, from: Data($0.utf8))
      }.first { $0.type == "result" }
      guard let event, event.is_error != true, let text = event.result else {
        throw DittoError("Claude couldn’t complete the image request.")
      }
      reply = text.trimmingCharacters(in: trimming)
    } else {
      reply = output
    }
    guard reply.nonBlank != nil else { throw DittoError("\(rawValue) returned an empty response.") }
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
