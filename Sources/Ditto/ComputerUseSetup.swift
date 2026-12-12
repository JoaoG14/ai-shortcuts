import CryptoKit
import SwiftUI

@MainActor
final class ComputerUseSetup: ObservableObject {
  enum State: Equatable {
    case off, missing, installing, ready, failed(String)
  }

  @Published private(set) var state: State = .off
  var enabled: Bool { state != .off }
  var ready: Bool { state == .ready }
  private let preferences: UserDefaults
  private let driver: DriverInstallation
  private var installation: Task<Void, Never>?

  init(preferences: UserDefaults = .standard, driver: DriverInstallation = .init()) {
    self.preferences = preferences
    self.driver = driver
    if preferences.bool(forKey: "computerUseEnabled") {
      state = driver.installed ? .ready : .missing
    }
  }

  func setEnabled(_ enabled: Bool) {
    installation?.cancel()
    installation = nil
    preferences.set(enabled, forKey: "computerUseEnabled")
    state = enabled ? (driver.installed ? .ready : .missing) : .off
  }

  func install() {
    guard enabled, !ready, state != .installing else { return }
    state = .installing
    installation = Task {
      do {
        try await driver.downloadAndInstall()
        if !Task.isCancelled { state = .ready }
      } catch {
        if !Task.isCancelled { state = .failed(error.localizedDescription) }
      }
    }
  }

  func executable() async throws -> URL {
    guard ready else { throw DittoError("Set up Computer use in Settings.") }
    do {
      try await driver.verify()
    } catch {
      if !Task.isCancelled && enabled { state = .failed("Reinstall Cua Driver to continue.") }
      throw error
    }
    try Task.checkCancellation()
    guard ready else { throw CancellationError() }
    return driver.executable
  }
}

struct ComputerUseSettings: View {
  @EnvironmentObject var setup: ComputerUseSetup
  @EnvironmentObject var app: AppController
  @State private var confirming = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Toggle(isOn: Binding(get: { setup.enabled }, set: { enabled in
        setup.setEnabled(enabled)
        if !enabled { app.stopComputerUse() }
        if setup.state == .missing { confirming = true }
      })) {
        HStack(spacing: 8) {
          Text("Computer use").font(.rounded(16))
          Text("Beta").font(.rounded(11, .bold)).foregroundStyle(.blue)
            .padding(.horizontal, 7).padding(.vertical, 3).background(.blue.opacity(0.1), in: Capsule())
          Spacer()
          if setup.state == .installing {
            ProgressView().controlSize(.small)
            Text("Installing Cua Driver…").font(.rounded(13)).foregroundStyle(.secondary)
          }
        }
      }
      .toggleStyle(.switch).buttonPointer().accessibilityLabel("Computer use beta")
      .alert("Install Cua Driver?", isPresented: $confirming) {
        Button("Install") { setup.install() }
        Button("Cancel", role: .cancel) { setup.setEnabled(false) }
      } message: {
        Text("Computer use needs a 69 MB download. When you run a Computer use shortcut, your provider receives text and controls from the target window.")
      }
      if setup.state == .missing {
        Button("Install Cua Driver") { confirming = true }.buttonPointer()
      } else if case .failed(let message) = setup.state {
        HStack {
          Text(message).font(.rounded(13)).foregroundStyle(.secondary)
          Spacer()
          Button("Retry installation") { confirming = true }.buttonPointer()
        }
      }
    }
  }
}

/// Private to this app. Never install into /Applications or modify another Cua installation.
struct DriverInstallation {
  static let version = "0.47.13"
  private static let digest = "3fe34ae3435bb09aaafb6207022acd3d454cd2d43e87c3fa4dd8ca9072178b4a"
  private let directory: URL
  private var bundle: URL { directory.appending(path: "CuaDriver.app") }
  var executable: URL { bundle.appending(path: "Contents/MacOS/cua-driver") }
  var installed: Bool { FileManager.default.isExecutableFile(atPath: executable.path) }

  init(root: URL = URL.applicationSupportDirectory.appending(path: "AI Shortcuts/CuaDriver")) {
    directory = root.appending(path: Self.version)
  }

  func downloadAndInstall() async throws {
    let version = Self.version
    let url = URL(string: "https://github.com/trycua/cua/releases/download/cua-driver-rs-v\(version)/cua-driver-rs-\(version)-darwin-universal.tar.gz")!
    let (archive, response) = try await URLSession.shared.download(from: url)
    defer { try? FileManager.default.removeItem(at: archive) }
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw DittoError("Couldn’t download Cua Driver.")
    }
    try await install(archive: archive)
  }

  func install(archive: URL) async throws {
    try Task.checkCancellation()
    let hash = SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe))
    guard hash.map({ String(format: "%02x", $0) }).joined() == Self.digest else {
      throw DittoError("Cua Driver didn’t pass the download check.")
    }
    let files = FileManager.default
    let staging = directory.appending(path: UUID().uuidString)
    try files.createDirectory(at: staging, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: staging) }
    let candidate = staging.appending(path: "CuaDriver.app")
    try run("/usr/bin/tar", ["-xzf", archive.path, "-C", staging.path, "--strip-components=1",
      "cua-driver-rs-\(Self.version)-darwin-universal/CuaDriver.app"])
    try checkSignature(candidate)
    try Task.checkCancellation()
    if files.fileExists(atPath: bundle.path) {
      _ = try files.replaceItemAt(bundle, withItemAt: candidate)
    } else {
      try files.moveItem(at: candidate, to: bundle)
    }
  }

  func verify() async throws {
    guard installed else { throw DittoError("Reinstall Cua Driver in Settings.") }
    try checkSignature(bundle)
  }

  private func checkSignature(_ app: URL) throws {
    let requirement = #"anchor apple generic and identifier "com.trycua.driver" and certificate leaf[subject.OU] = "YCK386LBJ7""#
    try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=\(requirement)", app.path])
  }

  private func run(_ path: String, _ arguments: [String]) throws {
    try Task.checkCancellation()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw DittoError("Couldn’t unpack or verify Cua Driver. Reinstall it in Settings.")
    }
  }
}
