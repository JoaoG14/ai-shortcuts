import Foundation

struct ModelChoice {
  let id: String
  let efforts: [String]

  init(_ id: String, _ efforts: [String]) {
    self.id = id
    self.efforts = efforts
  }
}

extension Provider {
  var fallbackModels: [ModelChoice] {
    let basic = ["low", "medium", "high"]
    switch self {
    case .chatGPT:
      return ["gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.1-terra", "gpt-6.1-sol", "gpt-6-astra",
        "gpt-6-sol", "gpt-6-luna", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna"].map {
          ModelChoice($0, basic + ($0.hasSuffix("luna") ? ["xhigh", "max"] : ["xhigh", "max", "ultra"]))
        }
    case .claude:
      return ["opus", "claude-fable-5-1[1m]", "sonnet", "haiku"].map { ModelChoice($0, basic + ["xhigh", "max"]) }
    case .grok:
      return ["grok-4.7", "grok-4.7-build-fast", "grok-4.6", "grok-4.5"].map {
        ModelChoice($0, $0 == "grok-4.5" ? basic : basic + ["xhigh"])
      }
    case .gemini:
      return ["auto", "auto-gemini-3", "auto-gemini-2.5", "pro", "flash", "flash-lite",
        "gemini-4-hydrogen", "gemini-4-neon", "gemini-4-argon", "gemini-4-carbon",
        "gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.5-flash", "gemini-3-flash", "gemini-3-flash-preview",
        "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3.1-pro-preview",
        "gemini-3.1-pro-preview-customtools", "gemini-3-pro-preview", "gemini-2.5-pro",
        "gemini-2.5-flash", "gemini-2.5-flash-lite", "gemma-4-31b-it", "gemma-4-26b-a4b-it"
      ].map(Self.geminiChoice)
    case .deepSeek:
      return [ModelChoice("deepseek-v4-pro", []), ModelChoice("deepseek-v4-flash", [])]
    case .openCode:
      return ["deepseek/deepseek-v4-pro", "deepseek/deepseek-v4-flash", "anthropic/claude-sonnet-5-5"].map {
        ModelChoice($0, [])
      }
    case .qwen:
      return [ModelChoice("qwen3-coder-plus", [])]
    case .ollama:
      return ["llama3.2", "qwen3-coder", "gemma4"].map { ModelChoice($0, ["low", "medium", "high"]) }
    case .copilot:
      return ["gpt-6-astra", "claude-haiku-4.5", "fusion"].map {
        ModelChoice($0, ["low", "medium", "high", "xhigh"])
      }
    case .mistral:
      return ["devstral-2", "mistral-medium-3.5"].map {
        ModelChoice($0, ["off", "low", "medium", "high", "xhigh", "max"])
      }
    }
  }

  static func geminiChoice(_ id: String) -> ModelChoice {
    let levels: [String]
    switch id {
    case "gemini-3-pro-preview": levels = ["low", "high"]
    case "gemini-4-neon", "gemini-4-hydrogen": levels = ["low", "medium", "high", "xhigh"]
    case "gemini-4-carbon", "gemini-4-argon", "gemini-3.8-flash", "gemini-3.1-pro-preview",
      "gemini-3.1-pro-preview-customtools", "gemini-2.5-pro", "gemini-2.5-flash", "gemini-2.5-flash-lite":
      levels = ["low", "medium", "high"]
    case "gemini-3.6-flash", "gemini-3.5-flash", "gemini-3-flash", "gemini-3-flash-preview",
      "gemini-3.5-flash-lite", "gemini-3.1-flash-lite": levels = ["minimal", "low", "medium", "high"]
    default: levels = []
    }
    return ModelChoice(id, levels)
  }

  @MainActor private static var recentCatalogs: [Provider: (expires: ContinuousClock.Instant, models: [ModelChoice])] = [:]

  @MainActor func loadModels() async -> [ModelChoice] {
    if let cached = Self.recentCatalogs[self], cached.expires > .now { return cached.models }
    let models = await readModels()
    guard !models.isEmpty, !Task.isCancelled else { return fallbackModels }
    Self.recentCatalogs[self] = (.now + .seconds(60), models)
    return models
  }

  private func readModels() async -> [ModelChoice] {
    typealias Object = [String: Any]
    let home = FileManager.default.homeDirectoryForCurrentUser
    do {
      var models: [ModelChoice] = []
      switch self {
      case .chatGPT:
        let folder = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
          ?? home.appendingPathComponent(".codex")
        let live = try? await catalogOutput(["debug", "models"])
        let data = try live ?? Data(contentsOf: folder.appendingPathComponent("models_cache.json"))
        let json = try JSONSerialization.jsonObject(with: data) as? Object
        for row in json?["models"] as? [Object] ?? [] where row["visibility"] as? String == "list" {
          guard let id = row["slug"] as? String else { continue }
          let levels = row["supported_reasoning_levels"] as? [Object] ?? []
          models.append(ModelChoice(id, levels.compactMap { $0["effort"] as? String }))
        }
      case .grok:
        let listing = try? await catalogOutput(["models"])
        let data = try Data(contentsOf: home.appendingPathComponent(".grok/models_cache.json"))
        let json = try JSONSerialization.jsonObject(with: data) as? Object
        for (id, row) in json?["models"] as? [String: Object] ?? [:] {
          guard let info = row["info"] as? Object, info["hidden"] as? Bool != true else { continue }
          let levels = info["reasoning_efforts"] as? [Object] ?? []
          models.append(ModelChoice(id, levels.compactMap { $0["id"] as? String }))
        }
        models.sort { $0.id.localizedStandardCompare($1.id) == .orderedDescending }
        if let listing, let line = String(decoding: listing, as: UTF8.self).split(separator: "\n")
          .first(where: { $0.hasPrefix("Default model: ") }),
          let model = models.first(where: { $0.id == String(line.dropFirst("Default model: ".count)) }) {
          models.insert(ModelChoice("", model.efforts), at: 0)
        }
      case .claude:
        let request = #"{"type":"control_request","request_id":"catalog","request":{"subtype":"initialize"}}"#
        let data = try await catalogOutput(["-p", "--input-format", "stream-json", "--output-format",
          "stream-json", "--verbose", "--no-session-persistence", "--tools", "", "--setting-sources", ""],
          input: request + "\n")
        for line in data.split(separator: 10) {
          guard let json = try? JSONSerialization.jsonObject(with: Data(line)) as? Object,
            let response = json["response"] as? Object, response["request_id"] as? String == "catalog",
            let payload = response["response"] as? Object else { continue }
          for row in payload["models"] as? [Object] ?? [] {
            guard let id = row["value"] as? String else { continue }
            models.append(ModelChoice(id == "default" ? "" : id, row["supportedEffortLevels"] as? [String] ?? []))
          }
        }
      case .gemini:
        let data = try await catalogOutput(["--list-models", "--output-format", "json"])
        let rows = try JSONSerialization.jsonObject(with: data) as? [Object] ?? []
        models = rows.compactMap { $0["modelId"] as? String }.map(Self.geminiChoice)
      case .ollama:
        let data = try await catalogOutput(["list"])
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n").dropFirst() {
          guard let name = line.split(whereSeparator: \.isWhitespace).first else { continue }
          models.append(ModelChoice(String(name), ["low", "medium", "high"]))
        }
      case .openCode:
        let data = try await catalogOutput(["models"])
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
          let id = line.trimmingCharacters(in: .whitespaces)
          guard id.contains("/") else { continue }
          models.append(ModelChoice(id, []))
        }
      case .deepSeek, .qwen, .copilot, .mistral:
        break
      }
      return models
    } catch { return [] }
  }

  private func catalogOutput(_ arguments: [String], input: String = "") async throws -> Data {
    guard let executable else { throw DittoError("CLI unavailable") }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("output")
    try Data().write(to: file)
    let output = try FileHandle(forWritingTo: file)
    defer { try? output.close() }
    let process = Process()
    process.executableURL = executable
    process.currentDirectoryURL = dir
    process.environment = ProcessInfo.processInfo.environment.merging(["PATH": Self.searchPath]) { _, path in path }
    process.arguments = arguments
    let pipe = Pipe()
    process.standardInput = pipe
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
    try pipe.fileHandleForWriting.close()
    try await run(process, timeout: .seconds(8))
    guard process.terminationStatus == 0 else { throw DittoError("Model catalog unavailable") }
    return try Data(contentsOf: file)
  }
}
