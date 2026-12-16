import Foundation
import Testing
import UIKit
import XCUIAutomation

/// Captures App Store screens from scripted app states. Run through `make previews`, which
/// passes `SCREENSHOTS_OUTPUT` and `SCREENSHOTS_RECEIPT`. Each shot is written in light and dark
/// appearance as a PNG beside JSON manifests that `ScreenshotComposer` reads. Each test is named
/// for what `make previews of=` calls it.
@Suite(.serialized, .enabled(if: ScenarioCapture.environment != nil, "Run through make previews."))
final class StoreScreenshots: ScenarioCapture {
  @Test func reading() throws {
    let rows = 8
    try capture(
      name: "02-reading",
      scenario: "reading",
      highlight: "receipt-reading-status",
      arguments: ["-ScreenshotReadingRows", "\(rows)"]
    ) { app in
      let label = app.descendants(matching: .any)
        .matching(NSPredicate(format: "label CONTAINS %@", "\(rows) items")).firstMatch
      try #require(label.waitForExistence(timeout: 10), "\(rows) items never appeared")
    }
  }

  @Test func split() throws {
    try capture(name: "03-split", scenario: "split", highlight: "receipt-participants") { app in
      try self.waitForHighlight("receipt-participants")
      for name in ["Jillian", "Will"] {
        app.buttons[name].firstMatch.tap()
      }
    }
  }

  @Test func requests() throws {
    try capture(name: "04-requests", scenario: "requests", highlight: "request-Jillian") { app in
      try self.waitForHighlight("request-Jillian")
      self.scrollPaymentsToEnd(app)
    }
  }

  @Test func share() throws {
    try capture(
      name: "05-share",
      scenario: "groupShare",
      highlight: "group-message-button",
      arguments: ["-groupShareIncludesEveryBreakdown", "YES"])
  }

  @Test func library() throws {
    try capture(
      name: "01-library", scenario: "library", highlight: "library-row-Comedy Cellar")
  }

  /// The receipt being read for the App Store search result, in the header's colors.
  @Test func search() throws {
    let rows = 8
    try capture(
      name: "search",
      scenario: "reading",
      highlight: "receipt-reading-status",
      arguments: [
        "-ScreenshotReadingRows", "\(rows)",
        "-ScreenshotBackgroundStyle", Self.artworkStyle,
      ]
    ) { app in
      let label = app.descendants(matching: .any)
        .matching(NSPredicate(format: "label CONTAINS %@", "\(rows) items")).firstMatch
      try #require(label.waitForExistence(timeout: 10), "\(rows) items never appeared")
    }
  }

  /// Everyone's breakdown slips for the App Store header, which the app draws itself. They are
  /// written to `breakdowns` beside the appearance directories.
  @Test func header() throws {
    let (output, receipt) = try #require(Self.environment)
    let directory = output.appending(path: "breakdowns", directoryHint: .isDirectory)
    try? FileManager.default.removeItem(at: directory)
    let app = XCUIApplication()
    app.launchArguments = [
      "-ScreenshotScenario", "breakdowns",
      "-ScreenshotReceipt", receipt,
      "-ScreenshotBreakdowns", directory.path,
      "-ScreenshotBackgroundStyle", Self.artworkStyle,
    ]
    app.launch()
    defer { app.terminate() }

    let manifest = directory.appending(path: "breakdowns.json")
    let deadline = Date().addingTimeInterval(20)
    while !FileManager.default.fileExists(atPath: manifest.path) {
      guard Date() < deadline else { throw CaptureError.breakdownsNeverWritten }
      settle(for: 0.25)
    }
  }

  /// The receipt colors of the header and search artwork, which match the app icon.
  private static let artworkStyle = "mint/blue"

  /// The in-app purchase's review screenshot, which App Review sees instead of customers.
  @Test func paywall() throws {
    try capture(
      name: "06-paywall", scenario: "paywall", highlight: "unlimited-reading-purchase")
  }

  /// Launches `scenario` in each appearance, runs `prepare`, waits for the app to draw
  /// `highlight`, and writes the screen with its manifests. Each appearance gets its own launch
  /// because changing XCUIDevice's appearance under a running app never reaches iPhone Duo's
  /// inner display.
  private func capture(
    name: String,
    scenario: String,
    highlight: String,
    arguments: [String] = [],
    prepare: (XCUIApplication) throws -> Void = { _ in }
  ) throws {
    let (root, receipt) = try #require(Self.environment)
    let highlights = root.appending(path: "\(name).highlights.json")
    for appearance in Appearance.allCases {
      let directory = root.appending(path: appearance.rawValue, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try? FileManager.default.removeItem(at: directory.appending(path: "\(name).highlights.json"))

      let app = launch(
        scenario: scenario, receipt: receipt, highlights: highlights, appearance: appearance,
        arguments: ["-ScreenshotAppearance", appearance.rawValue] + arguments)
      defer { app.terminate() }
      let screenshot: UIImage
      do {
        try waitForHighlight(Self.readyHighlight)
        try prepare(app)
        screenshot = try settledScreenshot(of: app, highlight: highlight)
      } catch {
        try writeFailure(of: app, named: name, to: directory)
        throw error
      }

      let navigationBar = app.navigationBars.firstMatch
      let manifest = CaptureManifest(
        scale: screenshot.scale,
        contentTop: navigationBar.exists ? navigationBar.frame.minY : 0)
      try screenshot.pngData()?.write(to: directory.appending(path: "\(name).png"))
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      try encoder.encode(manifest).write(to: directory.appending(path: "\(name).json"))
      try FileManager.default.copyItem(
        at: highlights, to: directory.appending(path: "\(name).highlights.json"))
    }
    try FileManager.default.removeItem(at: highlights)
  }

  /// The screen once `highlight` has stopped moving, retaken if it moves while the screenshot is
  /// taken, so the frame the composer lifts matches the pixels under it.
  private func settledScreenshot(of app: XCUIApplication, highlight: String) throws -> UIImage {
    for _ in 0..<3 {
      let frame = try waitForStableHighlight(highlight)
      let screenshot = screenshot(of: app)
      if highlightFrame(highlight) == frame { return screenshot }
    }
    throw CaptureError.highlightNeverSettled(highlight)
  }

  /// Scrolls the payments page just far enough to bring its group breakdown button out from under
  /// the page switcher, unless that would scroll the page's top away.
  private func scrollPaymentsToEnd(_ app: XCUIApplication) {
    let button = app.buttons["Share Group Breakdown"].firstMatch
    let switcher = app.tabBars.firstMatch
    guard button.exists, switcher.exists, button.frame.maxY > switcher.frame.minY else { return }
    let distance = button.frame.maxY - switcher.frame.minY + 16
    // On a screen too short for both, such as iPhone Duo's cover, the page's top matters more.
    let top = app.staticTexts["Your Share"].firstMatch
    let navigationBar = app.navigationBars.firstMatch
    if top.exists, navigationBar.exists,
      top.frame.minY - distance < navigationBar.frame.maxY
    {
      return
    }
    // A slow drag that holds before letting go scrolls just that far, where a swipe flings on.
    let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
    start.press(
      forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
      withVelocity: .slow, thenHoldForDuration: 0.5)
    settle(for: 1)
  }
}

/// The captured screen's pixel scale and where its content starts below the status bar, in
/// points. The app writes highlighted frames beside it.
private struct CaptureManifest: Encodable {
  let scale: CGFloat
  let contentTop: CGFloat
}
