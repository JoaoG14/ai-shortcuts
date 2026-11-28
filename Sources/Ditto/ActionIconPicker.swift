import SwiftUI

struct ActionIconPicker: View {
  @Binding var action: TextAction

  private static let symbols: [(name: String, label: String)] = [
    ("sparkle", "Sparkle"), ("pencil", "Pencil"), ("textformat", "Text"),
    ("text.alignleft", "Align left"), ("doc.text", "Document"), ("envelope", "Envelope"),
    ("bolt.fill", "Bolt"), ("star", "Star"), ("checklist", "Checklist"),
    ("bubble.left", "Message"), ("bookmark", "Bookmark"), ("list.clipboard", "Clipboard"),
    ("chevron.left.forwardslash.chevron.right", "Code"), ("terminal", "Terminal"),
    ("arrow.up.forward.square", "Open"), ("checkmark", "Checkmark"),
    ("folder", "Folder"), ("tag", "Tag"),
    ("sparkles", "Sparkles"), ("globe", "Globe"), ("textformat.abc", "Spelling"),
    ("arrow.up.left.and.arrow.down.right", "Expand"), ("lightbulb", "Light bulb"),
    ("wand.and.stars", "Wand"),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Change icon").font(.rounded(16))
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 4), count: 6), spacing: 4) {
        ForEach(Self.symbols, id: \.name) { symbol in
          let selected = action.icon == symbol.name
          Button { action.icon = symbol.name } label: {
            Group {
              if symbol.name == "textformat.abc" { Text(verbatim: "Abc").font(.rounded(13)) }
              else { Image(systemName: symbol.name).font(.system(size: 17, weight: .medium)) }
            }
            .foregroundStyle(selected ? Color.white : .primary)
            .frame(width: 36, height: 36)
            .background(selected ? action.color : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain).buttonPointer().help(symbol.label)
          .accessibilityLabel(symbol.label).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      Divider()
      HStack(spacing: 0) {
        ForEach(ActionTint.pickerOrder, id: \.self) { tint in
          let selected = action.actionTint == tint
          let label = String(describing: tint).capitalized
          Button { action.tint = tint.rawValue } label: {
            Circle().fill(tint.color).frame(width: 23, height: 23)
              .overlay {
                if selected {
                  Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tint == .yellow ? Color.black : .white)
                }
              }
              .frame(maxWidth: .infinity).frame(height: 30).contentShape(Rectangle())
          }
          .buttonStyle(.plain).buttonPointer().help(label)
          .accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
    }
    .padding(14).frame(width: 266)
  }
}
