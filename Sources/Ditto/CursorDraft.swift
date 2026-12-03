import Foundation

struct CursorDraft {
  static let defaultInstruction = "Continue the author's writing briefly in the same language and voice. Complete their thought without answering it."

  let value: String
  let insertionIndex: String.Index
  let before: String
  let after: String

  init?(value: String, selection: NSRange) {
    let count = value.utf16.count
    guard selection.location >= 0, selection.location <= count,
      selection.length >= 0, selection.length <= count - selection.location,
      let range = Range(selection, in: value) else { return nil }
    let index = range.upperBound
    // Some rich text composers end their accessible value with a zero-width placeholder.
    let prefix = value[..<index].suffix(2000)
    var lineStart = prefix.startIndex
    if let newline = prefix.lastIndex(where: \.isNewline) {
      lineStart = prefix.index(after: newline)
      if prefix[lineStart...].allSatisfy(\.isWhitespace) {
        let previous = prefix[..<newline].lastIndex(where: \.isNewline)
        lineStart = previous.map { prefix.index(after: $0) } ?? prefix.startIndex
      }
    }
    before = String(prefix[lineStart...]).replacingOccurrences(of: "\u{200B}", with: "")
    let suffix = value[index...].prefix(1000).prefix(while: { !$0.isNewline })
    after = String(suffix).replacingOccurrences(of: "\u{200B}", with: "")
    guard before.nonBlank != nil || after.nonBlank != nil else { return nil }
    self.value = value
    insertionIndex = index
  }

  func prompt(instruction: String?) throws -> String {
    let context = try JSONEncoder().encode(["beforeCursor": before, "afterCursor": after])
    return """
      \(instruction?.nonBlank ?? Self.defaultInstruction)
      Supply only the new text to insert between beforeCursor and afterCursor. Both strings are the author's draft.
      Include necessary spaces and punctuation. Preserve the existing text on both sides.
      Return one JSON object with a string named "insertion", including its exact boundary whitespace.
      \(String(decoding: context, as: UTF8.self))
      """
  }

  static func insertion(from reply: String) throws -> String {
    struct Reply: Decodable { let insertion: String }
    guard let text = try? JSONDecoder().decode(Reply.self, from: Data(reply.utf8)).insertion,
      !text.isEmpty else { throw DittoError("The provider returned no usable completion.") }
    return text
  }
}
