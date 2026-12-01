import SwiftUI

nonisolated enum ReadableWidth {
  /// The widest a single column of text and controls grows, so a screen as wide as iPhone Duo's
  /// unfolded display keeps its rows short enough to read across.
  static let maximum: CGFloat = 640
  /// The narrowest side margin the system gives lists and forms, below which they keep their own.
  private static let systemMargin: CGFloat = 20

  /// The side margin that narrows a scroll view of `width` to `maximum`, or `nil` to keep the
  /// system's margins, which phone-sized screens always do.
  static func margin(for width: CGFloat) -> CGFloat? {
    let margin = (width - maximum) / 2
    return margin > systemMargin ? margin : nil
  }
}

extension View {
  /// Narrows a list, form, or scroll view's content to `ReadableWidth.maximum`, centered, on
  /// screens much wider than a phone. Its background and scroll indicators still span the screen.
  func readableWidth() -> some View {
    modifier(ReadableWidthModifier())
  }

  /// Caps a view that isn't scrolling content, such as a bar, at `ReadableWidth.maximum`,
  /// centered in the width it's given.
  func readableWidthFrame() -> some View {
    frame(maxWidth: ReadableWidth.maximum)
      .frame(maxWidth: .infinity)
  }
}

private struct ReadableWidthModifier: ViewModifier {
  @State private var margin: CGFloat?

  func body(content: Content) -> some View {
    content
      .contentMargins(.horizontal, margin, for: .scrollContent)
      .onGeometryChange(for: CGFloat?.self) {
        ReadableWidth.margin(for: $0.size.width)
      } action: { margin in
        self.margin = margin
      }
  }
}
