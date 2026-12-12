import AppKit
import SwiftUI

/// Index math for dragging a row of fixed height through a list.
enum ActionReorder {
  /// The slot a row lands in after moving `translation` points from `index`.
  static func destination(from index: Int, translation: CGFloat, stride: CGFloat, count: Int) -> Int {
    guard count > 0, stride > 0 else { return 0 }
    let slot = Int((CGFloat(index) + translation / stride).rounded())
    return min(max(slot, 0), count - 1)
  }

  /// How far a resting row slides to open a gap while another row moves from `from` to `to`.
  static func shift(row: Int, from: Int, to: Int, stride: CGFloat) -> CGFloat {
    if from < to, row > from, row <= to { return -stride }
    if from > to, row >= to, row < from { return stride }
    return 0
  }

  /// Lets a row travel freely between the first and last slot, then resists past either end.
  static func clamp(translation: CGFloat, index: Int, count: Int, stride: CGFloat) -> CGFloat {
    let lower = -CGFloat(index) * stride
    let upper = CGFloat(max(count - 1 - index, 0)) * stride
    if translation < lower { return lower - rubberBand(lower - translation) }
    if translation > upper { return upper + rubberBand(translation - upper) }
    return translation
  }

  private static func rubberBand(_ overshoot: CGFloat) -> CGFloat {
    let limit: CGFloat = 24
    return limit * (1 - 1 / (overshoot / limit + 1))
  }
}

extension Array {
  mutating func move(from source: Int, to destination: Int) {
    guard source != destination, indices.contains(source), indices.contains(destination) else { return }
    insert(remove(at: source), at: destination)
  }
}

/// The actions page list. Click a row to edit it; drag a row to change its place.
struct ActionList: View {
  static let rowHeight: CGFloat = 70
  private static let stride = rowHeight + 1
  private static let space = "ActionList"

  @EnvironmentObject var computerUse: ComputerUseSetup
  @Binding var actions: [TextAction]
  var provider: Provider?
  var open: (TextAction) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var drag: Drag?

  private struct Drag {
    var id: TextAction.ID
    var from: Int
    var translation: CGFloat = 0
    var target: Int
  }

  private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.26, extraBounce: 0.04) }

  var body: some View {
    VStack(spacing: 1) {
      ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
        row(action, at: index)
      }
    }
    .background(alignment: .top) { dividers }
    .coordinateSpace(name: Self.space)
  }

  /// Separators stay put so rows slide over them instead of carrying them along.
  private var dividers: some View {
    VStack(spacing: Self.rowHeight) {
      ForEach(1..<max(actions.count, 1), id: \.self) { _ in
        Divider().frame(height: 1)
      }
    }
    .padding(.top, Self.rowHeight)
    .accessibilityHidden(true)
  }

  private func row(_ action: TextAction, at index: Int) -> some View {
    let lifted = drag?.id == action.id
    return Button {
      open(action)
    } label: {
      HStack(spacing: 13) {
        ActionIcon(action: action)
        Text(action.displayName(default: provider)).font(.rounded(16))
        Spacer()
        HStack(spacing: 21) {
          if action.result == .computerUse && !computerUse.ready {
            Text("Computer use off").font(.rounded(13)).foregroundStyle(.secondary)
          } else if let shortcut = action.shortcut { ShortcutKeycaps(shortcut: shortcut) }
          else { Text("Set shortcut").font(.caption).foregroundStyle(.secondary) }
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            .frame(width: 13)
        }
      }
      .padding(.trailing, 20).frame(height: Self.rowHeight).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .buttonPointer(grabbing: lifted)
    .background { LiftedCard(lifted: lifted, animation: motion) }
    .offset(y: offset(for: action.id, at: index))
    .zIndex(lifted ? 1 : 0)
    .animation(lifted ? nil : motion, value: drag?.target)
    .highPriorityGesture(dragGesture(for: action, at: index))
    .contextMenu { moveMenu(at: index) }
    .accessibilityHint("Drag to reorder")
    .accessibilityActions {
      if index > 0 { Button("Move up") { move(from: index, to: index - 1) } }
      if index < actions.count - 1 { Button("Move down") { move(from: index, to: index + 1) } }
    }
  }

  private func offset(for id: TextAction.ID, at index: Int) -> CGFloat {
    guard let drag else { return 0 }
    if drag.id == id { return drag.translation }
    return ActionReorder.shift(row: index, from: drag.from, to: drag.target, stride: Self.stride)
  }

  private func dragGesture(for action: TextAction, at index: Int) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
      .onChanged { value in
        if drag == nil { drag = Drag(id: action.id, from: index, target: index) }
        guard var current = drag, current.id == action.id else { return }
        current.translation = ActionReorder.clamp(
          translation: value.translation.height, index: current.from,
          count: actions.count, stride: Self.stride)
        let target = ActionReorder.destination(
          from: current.from, translation: current.translation,
          stride: Self.stride, count: actions.count)
        if target != current.target {
          NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        current.target = target
        drag = current
      }
      .onEnded { _ in
        guard let current = drag, current.id == action.id else { return }
        withAnimation(motion) {
          actions.move(from: current.from, to: current.target)
          drag = nil
        }
      }
  }

  @ViewBuilder private func moveMenu(at index: Int) -> some View {
    let last = actions.count - 1
    Button("Move to Top") { move(from: index, to: 0) }.disabled(index == 0)
    Button("Move Up") { move(from: index, to: index - 1) }.disabled(index == 0)
    Button("Move Down") { move(from: index, to: index + 1) }.disabled(index == last)
    Button("Move to Bottom") { move(from: index, to: last) }.disabled(index == last)
  }

  private func move(from source: Int, to destination: Int) {
    withAnimation(motion) { actions.move(from: source, to: destination) }
  }
}

/// The raised surface under a row while it's being dragged.
private struct LiftedCard: View {
  @Environment(\.colorScheme) private var scheme
  var lifted: Bool
  var animation: Animation?

  var body: some View {
    let dark = scheme == .dark
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    shape
      .fill(dark ? Color(white: 0.17) : Color(nsColor: .textBackgroundColor))
      .overlay(shape.strokeBorder(Color.primary.opacity(dark ? 0.10 : 0.06)))
      .shadow(color: .black.opacity(dark ? 0.45 : 0.10), radius: 14, y: 6)
      .padding(.leading, -14)
      .padding(.trailing, 6)
      .opacity(lifted ? 1 : 0)
      .scaleEffect(lifted ? 1 : 0.98)
      .animation(animation, value: lifted)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}
