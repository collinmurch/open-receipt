#if DEBUG
  import SwiftUI

  /// Every App Store shot `make previews` captures, staged one after another in a single launch.
  ///
  /// `Tools/Screenshots/capture.sh` passes the shots to stage as `-ScreenshotTour <shot,...>` and
  /// the folder they go to as `-ScreenshotOutput <path>`. Each shot is shown in light and then dark
  /// appearance. Once its screen is still, the app writes its manifests, prints `capture <path>`,
  /// and waits for the script to put the picture there. It prints `done` after the last one and quits.
  @Observable
  final class ScreenshotTour {
    /// A shot, named as `make previews of=` calls it.
    enum Shot: String {
      case library, reading, split, requests, share, search, paywall, header

      /// What the shot's files are called, which orders them as the App Store shows them.
      var fileName: String {
        switch self {
        case .library: "01-library"
        case .reading: "02-reading"
        case .split: "03-split"
        case .requests: "04-requests"
        case .share: "05-share"
        case .paywall: "06-paywall"
        case .search, .header: rawValue
        }
      }

      var kind: ScreenshotScenario.Kind {
        switch self {
        case .library: .library
        case .reading, .search: .reading
        case .split: .splitSelecting
        case .requests: .requests
        case .share: .groupShare
        case .paywall: .paywall
        case .header: .breakdowns
        }
      }

      /// The element `ScreenshotComposer` lifts off the shot, or nil for the header, whose slips
      /// the app draws itself.
      var highlight: String? {
        switch self {
        case .library: "library-row-Comedy Cellar"
        case .reading, .search: "receipt-reading-status"
        case .split: "receipt-participants"
        case .requests: "request-Jillian"
        case .share: "group-message-button"
        case .paywall: "unlimited-reading-purchase"
        case .header: nil
        }
      }

      /// The receipt colors of the header and search artwork, which match the app icon.
      var backgroundStyle: String? {
        self == .search || self == .header ? "mint/blue" : nil
      }
    }

    static let launched: ScreenshotTour? = {
      guard let names = LaunchArguments.string("ScreenshotTour") else { return nil }
      let shots = names.split(separator: ",").map { name in
        guard let shot = Shot(rawValue: String(name)) else {
          preconditionFailure("Unknown screenshot shot \(name).")
        }
        return shot
      }
      guard let output = LaunchArguments.string("ScreenshotOutput"),
        let receipt = LaunchArguments.string("ScreenshotReceipt")
      else { preconditionFailure("A screenshot tour needs a receipt and an output folder.") }
      return ScreenshotTour(
        shots: shots, receipt: receipt, output: URL(filePath: output, directoryHint: .isDirectory))
    }()

    /// How long a shot's highlight stays in one place before its screen counts as still. Layout
    /// can move after a view first draws, such as when images it waits on load.
    private static let stillness = Duration.milliseconds(500)
    private static let timeout = Duration.seconds(20)

    /// A scenario on screen, whose view is built anew for each stop.
    struct Stop: Identifiable {
      let id: UUID
      let scenario: ScreenshotScenario
    }

    private(set) var current: Stop?
    private let shots: [Shot]
    private let receipt: String
    private let output: URL

    private init(shots: [Shot], receipt: String, output: URL) {
      self.shots = shots
      self.receipt = receipt
      self.output = output
    }

    func run() async throws -> Never {
      for shot in shots {
        let scenario = try ScreenshotScenario(
          kind: shot.kind, receipt: receipt, backgroundStyle: shot.backgroundStyle)
        guard let highlight = shot.highlight else {
          try await scenario.writeBreakdowns(to: output.appending(path: "breakdowns"))
          continue
        }
        // Each appearance is staged afresh, since a screen that changes appearance can lay out
        // differently than one opened in it.
        for appearance in [UIUserInterfaceStyle.light, .dark] {
          ScreenshotHighlights.reset()
          show(appearance)
          current = Stop(id: UUID(), scenario: scenario)
          try await waitUntilStill(highlight)
          try await capture(shot, appearance: appearance)
        }
      }
      say("done")
      exit(0)
    }

    /// Draws every window in `appearance`. The device's own appearance never reaches iPhone Duo's
    /// inner display while the app runs.
    private func show(_ appearance: UIUserInterfaceStyle) {
      for window in windows { window.overrideUserInterfaceStyle = appearance }
    }

    private func waitUntilStill(_ highlight: String) async throws {
      let clock = ContinuousClock()
      let deadline = clock.now + Self.timeout
      var frames: [String: CGRect] = [:]
      var stillSince = clock.now
      while clock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
        if ScreenshotHighlights.frames != frames {
          frames = ScreenshotHighlights.frames
          stillSince = clock.now
        } else if frames[highlight] != nil, clock.now - stillSince >= Self.stillness {
          return
        }
      }
      throw ScreenshotTourError.neverStill(highlight)
    }

    /// Writes where the screen's elements are, then has the script take its picture.
    private func capture(_ shot: Shot, appearance: UIUserInterfaceStyle) async throws {
      let folder = output.appending(path: appearance == .dark ? "dark" : "light")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      try encoder.encode(manifest).write(to: folder.appending(path: "\(shot.fileName).json"))
      try encoder.encode(ScreenshotHighlights.frames)
        .write(to: folder.appending(path: "\(shot.fileName).highlights.json"))

      let picture = folder.appending(path: "\(shot.fileName).png")
      try? FileManager.default.removeItem(at: picture)
      say("capture \(picture.path)")
      let clock = ContinuousClock()
      let deadline = clock.now + Self.timeout
      while !FileManager.default.fileExists(atPath: picture.path) {
        guard clock.now < deadline else { throw ScreenshotTourError.neverCaptured(picture.path) }
        try await Task.sleep(for: .milliseconds(20))
      }
    }

    /// The screen's pixel scale and where its content starts below the status bar, in points.
    private struct Manifest: Encodable {
      let scale: CGFloat
      let contentTop: CGFloat
    }

    private var manifest: Manifest {
      let bar = windows.lazy.compactMap { Self.navigationBar(in: $0) }.first
      return Manifest(
        scale: windows.first?.traitCollection.displayScale ?? 1,
        contentTop: bar.map { $0.convert($0.bounds, to: nil).minY } ?? 0)
    }

    private static func navigationBar(in view: UIView) -> UINavigationBar? {
      if let bar = view as? UINavigationBar { return bar.isHidden ? nil : bar }
      return view.subviews.lazy.compactMap { navigationBar(in: $0) }.first
    }

    private var windows: [UIWindow] {
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }

    /// Tells the script something, a line at a time.
    private func say(_ line: String) {
      FileHandle.standardOutput.write(Data("\(line)\n".utf8))
    }
  }

  enum ScreenshotTourError: Error {
    case neverStill(String)
    case neverCaptured(String)
  }

  /// Shows each of the tour's shots in turn.
  struct ScreenshotTourView: View {
    let tour: ScreenshotTour

    var body: some View {
      Group {
        if let stop = tour.current {
          ScreenshotScenarioView(scenario: stop.scenario).id(stop.id)
        } else {
          Color.clear
        }
      }
      // The home indicator belongs to the device rather than the app being shown.
      .persistentSystemOverlays(.hidden)
      .task {
        do {
          try await tour.run()
        } catch {
          preconditionFailure("The screenshot tour stopped: \(error)")
        }
      }
    }
  }
#endif
