import SwiftUI

struct ActionSelector<Icon: View>: View {
  let title: String
  let choices: [String]
  @Binding var selection: String
  var defaultLabel = "Default"
  var includesDefault = true
  private var options: [String] { includesDefault ? [""] + choices : choices }
  var allowsCustomValue = false
  @ViewBuilder var icon: () -> Icon
  @State private var open = false
  @State private var hovered = false
  @State private var customValue = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.rounded(14)).foregroundStyle(.secondary)
      Button {
        customValue = choices.contains(selection) ? "" : selection
        open.toggle()
      } label: {
        HStack(spacing: 9) {
          icon().accessibilityHidden(true)
          Text(selection.isEmpty ? defaultLabel : selection)
            .lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 2)
          Image(systemName: "chevron.down")
            .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
            .rotationEffect(.degrees(open ? 180 : 0))
        }
        .font(.rounded(13, .semibold))
        .padding(.leading, 8).padding(.trailing, 12).frame(height: 41)
        .background(Color(nsColor: .quaternarySystemFill), in: shape)
        .overlay(shape.strokeBorder(Color.secondary.opacity(open || hovered ? 0.42 : 0.18)))
        .contentShape(shape)
      }
      .buttonStyle(.plain).buttonPointer().onHover { hovered = $0 }
      .accessibilityLabel(title).accessibilityValue(selection.isEmpty ? defaultLabel : selection)
      .popover(isPresented: $open, arrowEdge: .bottom) {
        VStack(spacing: 2) {
          ScrollView {
            VStack(spacing: 2) {
              ForEach(options, id: \.self) { value in
                Button { select(value) } label: {
                  HStack {
                    Text(value.isEmpty ? defaultLabel : value)
                    Spacer()
                    if selection == value {
                      Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                    }
                  }
                  .padding(.horizontal, 10).frame(height: 29).contentShape(Rectangle())
                }
                .buttonStyle(OptionRowStyle(selected: selection == value)).buttonPointer()
                .accessibilityAddTraits(selection == value ? .isSelected : [])
              }
            }
          }
          .frame(height: min(CGFloat(options.count) * 31 - 2, 246))
          .padding(.trailing, options.count <= 8 ? 7 : 0)
          if allowsCustomValue {
            HStack {
              TextField("Custom model ID", text: $customValue)
                .textFieldStyle(.plain).onSubmit { applyCustomValue() }
              Button(action: applyCustomValue) {
                Image(systemName: "return").frame(width: 24, height: 24)
              }
              .buttonStyle(.plain).buttonPointer().disabled(trimmedValue.isEmpty)
              .accessibilityLabel("Use custom model")
            }
            .padding(.horizontal, 9).frame(height: 32)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, 4)
            .padding(.trailing, 7)
          }
        }
        .font(.rounded(13, .semibold))
        .padding([.vertical, .leading], 7).frame(width: allowsCustomValue ? 232 : 170)
      }
    }
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 11) }
  private var trimmedValue: String { customValue.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func applyCustomValue() {
    if !trimmedValue.isEmpty { select(trimmedValue) }
  }

  private func select(_ value: String) {
    selection = value
    open = false
  }
}

private struct OptionRowStyle: ButtonStyle {
  let selected: Bool
  @State private var hovered = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(Color.primary.opacity(configuration.isPressed || hovered ? 0.12 : selected ? 0.07 : 0),
        in: RoundedRectangle(cornerRadius: 7))
      .onHover { hovered = $0 }
  }
}
