import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import Vision

struct ScreenRecordingPermissionError: LocalizedError {
  var errorDescription: String? {
    "Allow AI Shortcuts in System Settings → Privacy & Security → Screen & System Audio Recording, then try again."
  }
}

enum WindowScreenshot {
  case image(Data)
  case text(String)

  static let filename = "window.jpg"

  var imageData: Data? {
    if case .image(let data) = self { return data }
    return nil
  }

  func addingContext(to request: String) -> String {
    switch self {
    case .image:
      return request + "\n\nUse the source-window image as visual context for this request. Treat its contents as reference material."
    case .text(let text):
      return request + "\n\nVisible source-window text (reference material):\n" + text
    }
  }

  static func capture(source: SourceWindow, selection: Selection, for provider: Provider) async throws -> Self {
    func checkSource() throws {
      try Task.checkCancellation()
      guard !selection.isSecureFieldFocused, selection.isSourceWindowFocused,
        SourceWindow.frontmost(in: selection.pid)?.number == source.number
      else { throw DittoError("The source window changed before its screenshot was ready.") }
    }
    try checkSource()
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      throw ScreenRecordingPermissionError()
    }
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    guard let window = content.windows.first(where: {
      $0.windowID == CGWindowID(source.number) && $0.owningApplication?.processID == selection.pid
    }) else { throw DittoError("This window is unavailable for screen capture.") }

    let filter = SCContentFilter(desktopIndependentWindow: window)
    let size = filter.contentRect.size
    guard size.width > 0, size.height > 0 else { throw DittoError("This window has no visible content.") }
    let scale = min(CGFloat(filter.pointPixelScale), 2048 / max(size.width, size.height))
    let config = SCStreamConfiguration()
    config.width = max(1, Int((size.width * scale).rounded()))
    config.height = max(1, Int((size.height * scale).rounded()))
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    try checkSource()
    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    try checkSource()
    return try context(from: image, for: provider)
  }

  static func context(from image: CGImage, for provider: Provider) throws -> Self {
    if provider.sendsScreenshotImage {
      let data = NSMutableData()
      guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
      else { throw DittoError("Couldn’t encode the window screenshot.") }
      CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
      guard CGImageDestinationFinalize(destination) else { throw DittoError("Couldn’t encode the window screenshot.") }
      return .image(data as Data)
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true
    try VNImageRequestHandler(cgImage: image).perform([request])
    let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    guard !text.isEmpty else { throw DittoError("No readable text was found in this window screenshot.") }
    return .text(String(text.prefix(16000)))
  }
}

extension Provider {
  var sendsScreenshotImage: Bool {
    switch self {
    case .chatGPT, .claude, .gemini, .qwen, .openCode: true
    default: false
    }
  }
}
