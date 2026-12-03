import AppKit

enum SessionTerminal: String, CaseIterable {
  case terminal = "Terminal"
  case ghostty = "Ghostty"
  case iTerm = "iTerm2"

  @MainActor private var applicationURL: URL? {
    let id = switch self {
    case .terminal: "com.apple.Terminal"
    case .ghostty: "com.mitchellh.ghostty"
    case .iTerm: "com.googlecode.iterm2"
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
      FileManager.default.fileExists(atPath: url.path) else { return nil }
    return url
  }

  @MainActor static var installed: [Self] { allCases.filter { $0.applicationURL != nil } }

  @MainActor var availableOrDefault: Self { applicationURL == nil ? .terminal : self }

  @MainActor func open(_ script: URL) async throws {
    guard let app = applicationURL else {
      throw DittoError("Couldn’t find \(rawValue). Install it or choose another terminal in Settings.")
    }
    let config = NSWorkspace.OpenConfiguration()
    switch self {
    case .terminal, .iTerm:
      try await NSWorkspace.shared.open([script], withApplicationAt: app, configuration: config)
    case .ghostty:
      // Launch arguments only take effect when macOS starts a fresh instance.
      config.createsNewApplicationInstance = true
      config.arguments = ["-e", script.path]
      try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }
  }
}

extension Provider {
  var sessionName: String {
    switch self {
    case .chatGPT: "Codex"
    case .claude: "Claude Code"
    case .gemini: "Gemini CLI"
    case .grok: "Grok CLI"
    case .deepSeek: "DeepSeek"
    case .openCode: "OpenCode"
    case .qwen: "Qwen Code"
    case .ollama: "Ollama"
    case .copilot: "Copilot CLI"
    case .mistral: "Vibe"
    }
  }

  @MainActor func openSession(action: TextAction, selection: String, screenshot: WindowScreenshot? = nil, in terminal: SessionTerminal) async throws {
    guard let executable else { throw DittoError("Install \(tool) and connect it in Settings.") }
    let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true)
    let directory = support.appendingPathComponent("AI Shortcuts/Sessions/\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    do {
      let launcher = try prepareSession(in: directory, executable: executable, instruction: action.prompt,
        selection: selection, options: action.generation[self] ?? .init(), screenshot: screenshot)
      try await terminal.open(launcher)
    } catch {
      try? FileManager.default.removeItem(at: directory)
      throw error
    }
  }

  func prepareSession(in directory: URL, executable: URL, instruction: String?,
    selection: String, options: GenerationOptions, screenshot: WindowScreenshot? = nil) throws -> URL {
    let launcher = directory.appendingPathComponent("AI Shortcuts.command")
    let input = directory.appendingPathComponent(".initial-message")
    let request = instruction?.nonBlank.map { "\($0)\n\nSelected passage:\n\(selection)" } ?? selection
    var arguments = try modelArguments(for: options, in: directory)
    var message = screenshot?.addingContext(to: request) ?? request
    let imageFile = directory.appendingPathComponent(WindowScreenshot.filename)
    if let data = screenshot?.imageData {
      try data.write(to: imageFile)
      if self == .chatGPT {
        arguments += ["--image", imageFile.path]
      } else {
        message += "\nInspect the image in @" + WindowScreenshot.filename + " in this session directory."
      }
    }
    if let sessionPromptFlag { arguments.append(sessionPromptFlag) }

    // Leave stdin attached to the terminal. Use a file reference for messages too large for argv.
    let initial: String
    if message.utf8.count > 64 * 1024 || message.contains("\0") {
      try Data(message.utf8).write(to: directory.appendingPathComponent("request.txt"))
      initial = "Read my message in request.txt in this directory."
    } else {
      initial = message
    }
    try Data(initial.utf8).write(to: input)
    func quote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    let command = ([executable.path] + arguments).map(quote).joined(separator: " ")
    // Keep the image readable for the interactive session, then remove it when the CLI exits.
    let hasImage = screenshot?.imageData != nil
    let cleanup = hasImage ? "trap '/bin/rm -f \(WindowScreenshot.filename)' EXIT" : ""
    let launch = hasImage ? command : "exec " + command
    let script = """
      #!/bin/sh
      set -eu
      cd \(quote(directory.path))
      \(cleanup)
      export PATH=\(quote(Self.searchPath))
      message=$(/bin/cat .initial-message && printf .)
      /bin/rm -f .initial-message "$0"
      \(launch) "${message%.}"
      """
    try Data(script.utf8).write(to: launcher)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcher.path)
    return launcher
  }
}
