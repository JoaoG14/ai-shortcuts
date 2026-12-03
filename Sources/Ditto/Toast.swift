import SwiftUI

struct ToastMessage: Identifiable {
  let id = UUID()
  let text: String
  var isError = false
}

struct ToastLabel: View {
  let message: ToastMessage
  var fontSize: CGFloat = 13

  var body: some View {
    Label {
      Text(message.text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: message.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
        .foregroundStyle(message.isError ? Color.red : Color.green)
        .accessibilityHidden(true)
    }
    .font(.rounded(fontSize, .semibold))
  }
}

extension View {
  func toast(_ message: Binding<ToastMessage?>, alignment: Alignment = .top,
    topInset: CGFloat = 0, maxWidth: CGFloat = 520) -> some View {
    modifier(ToastOverlay(message: message, alignment: alignment, topInset: topInset, maxWidth: maxWidth))
  }
}

private struct ToastOverlay: ViewModifier {
  @Binding var message: ToastMessage?
  let alignment: Alignment
  let topInset: CGFloat
  let maxWidth: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .overlay(alignment: alignment) {
        if let message {
          ToastLabel(message: message)
            .lineLimit(2)
            .padding(.horizontal, 13).padding(.vertical, 7)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: maxWidth)
            .padding(.top, topInset)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
      }
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: message?.id)
      .task(id: message?.id) {
        guard let current = message else { return }
        AccessibilityNotification.Announcement(current.text).post()
        do { try await Task.sleep(for: .seconds(current.isError ? 6 : 3)) } catch { return }
        if message?.id == current.id { message = nil }
      }
  }
}
