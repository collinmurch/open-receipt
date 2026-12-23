import SwiftUI

extension View {
  /// Marks a view that App Store screenshots lift above the screen. Debug builds launched by
  /// `make previews` or into a scenario record where it is drawn; otherwise this does nothing.
  func screenshotHighlight(_ name: String) -> some View {
    modifier(ScreenshotHighlightModifier(name: name))
  }
}

private struct ScreenshotHighlightModifier: ViewModifier {
  let name: String

  @ViewBuilder
  func body(content: Content) -> some View {
    if ScreenshotHighlights.isCapturing {
      content.onGeometryChange(for: CGRect.self) { proxy in
        proxy.frame(in: .global)
      } action: { frame in
        ScreenshotHighlights.record(name, frame: frame)
      }
    } else {
      content
    }
  }
}

/// Where highlighted views are drawn, in points. They're also written to the path passed as
/// `-ScreenshotHighlights`, if any, which tells `make sim` a scenario is staged.
enum ScreenshotHighlights {
  /// Whether this build was launched into a scenario, or `make previews`' tour of them.
  static let isCapturing =
    LaunchArguments.string("ScreenshotScenario") != nil
    || LaunchArguments.string("ScreenshotTour") != nil

  /// Recorded once a scenario's screen is in place, so captures know the app is ready.
  static let readyName = "scenario-ready"

  private static let url = LaunchArguments.string("ScreenshotHighlights").map { URL(filePath: $0) }
  private(set) static var frames: [String: CGRect] = [:]

  static func record(_ name: String, frame: CGRect) {
    guard isCapturing else { return }
    frames[name] = frame
    guard let url else { return }
    try? JSONEncoder().encode(frames).write(to: url, options: .atomic)
  }

  /// Forgets every frame, before another screen is staged.
  static func reset() {
    frames = [:]
  }
}
