import SwiftUI

/// Whether a screen shows a second pane beside its content.
nonisolated enum PaneLayout {
  /// Whether a view of `size` fits two panes. Only a landscape display as wide as iPhone Duo's
  /// inner one does, so iPhones and the Duo's cover keep a single column.
  static func fits(_ size: CGSize) -> Bool {
    guard #available(iOS 27.1, *) else { return false }
    return size.width >= 700 && size.width > size.height
  }
}

/// A screen's content beside a second pane, on a display that `PaneLayout` fits two panes on.
/// Flat, the content takes `primaryRatio` of the width; partly folded, the panes settle on either
/// side of the fold.
struct TwoPanes<Primary: View, Secondary: View>: View {
  private static var gutter: CGFloat { 16 }

  var primaryRatio: CGFloat
  @ViewBuilder let primary: Primary
  @ViewBuilder let secondary: Secondary

  var body: some View {
    if #available(iOS 27.1, *) {
      // Lists inset only from the display's edges, so the panes are padded apart.
      ArrangementView {
        primary
          .padding(.trailing, Self.gutter / 2)
          .splitArrangementLayoutRatio(primaryRatio)
      } secondary: {
        secondary
          .padding(.leading, Self.gutter / 2)
      }
      .arrangementViewStyle(.split.axes(.horizontal))
    } else {
      primary
    }
  }
}
