import Foundation
import Testing
import XCUIAutomation

/// A user story, told as the steps a person takes through the app. Each subclass is one story,
/// whose documentation says who wants what and why, and each of its tests is one thing that must
/// hold, named the way you'd say it.
///
/// A test starts with `startAsNewUser(reading:)`, then taps and types its way through the app,
/// checking what it sees. Steps find what they act on by what it says, as a person or VoiceOver
/// would, and wait for it, so no step sleeps. Once a step fails, the steps after it do nothing,
/// since they'd only fail for the same reason. `make e2e` runs every story.
@MainActor
class Story {
  /// Open Receipt, as this test launched it.
  private let openReceipt = XCUIApplication()
  /// The app the steps act on: Open Receipt, until a story opens another, such as Photos.
  private(set) lazy var app = openReceipt
  /// Where the system asks for permission, over whichever app is open.
  private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  private var reads: [URL] = []
  private var freeReadsUsed = 0
  /// Whether a step has failed, which ends the story there.
  private var hasFailed = false

  /// Quits the apps the test opened. Xcode would otherwise quit them after the test, on the main
  /// actor, while the next test runs there, and stop that test as stalled. An app that outlives
  /// its test also can't be quit by the next one, which then can't launch its own.
  isolated deinit {
    if app != openReceipt { app.terminate() }
    openReceipt.terminate()
  }

  // MARK: Launching

  /// Starts the app as someone who has never used it. Its reads return the receipts in
  /// `Tests/Stories/Reads` that `reads` names, in order, and the last one repeats.
  func startAsNewUser(
    reading reads: String...,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    start(reading: reads, sourceLocation: sourceLocation)
  }

  /// Starts the app as someone who has used all their free reads but hasn't bought Unlimited
  /// Reading, reading as `startAsNewUser(reading:)` does.
  func startHavingUsedEveryFreeRead(
    reading reads: String...,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    start(reading: reads, freeReadsUsed: Self.freeReadLimit, sourceLocation: sourceLocation)
  }

  private func start(
    reading reads: [String], freeReadsUsed: Int = 0, sourceLocation: SourceLocation
  ) {
    self.freeReadsUsed = freeReadsUsed
    try? FileManager.default.removeItem(at: failureScreenshot)
    self.reads = reads.map { Self.stories.appending(path: "Reads/\($0).json") }
    for read in self.reads where !FileManager.default.fileExists(atPath: read.path) {
      fail("There's no read fixture at \(read.path).", sourceLocation: sourceLocation)
    }
    guard !hasFailed else { return }
    // What the person allowed is kept by the system rather than the app, so it's asked again.
    app.resetAuthorizationStatus(for: .photos)
    launch(asNewUser: true)
  }

  /// Quits the app and opens it again, keeping everything it saved.
  func relaunch() {
    guard !hasFailed else { return }
    app.terminate()
    launch(asNewUser: false)
  }

  /// Where the app notes where it counted the lines this story ran.
  private var coverage: URL {
    Self.repository.appending(path: ".build/e2e/coverage/\(Self.self)")
  }

  private func launch(asNewUser: Bool) {
    app = openReceipt
    app.launchArguments = [
      "-SimulatedPhotoImport", Self.repository.appending(path: Self.photo).path,
    ]
    app.launchEnvironment = [
      "STORY_READS": reads.map(\.path).joined(separator: ":"),
      "STORY_NEW_USER": asNewUser ? "1" : "0",
      "STORY_FREE_READS_USED": asNewUser ? String(freeReadsUsed) : "0",
      "STORY_COVERAGE": coverage.path,
    ]
    app.launch()
  }

  // MARK: Steps

  /// Taps the control that says `text`: its label is `text`, or starts with it as its first
  /// part, such as the row "Wings Single, Quantity 2, $30.00".
  func tap(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    control(text, sourceLocation: sourceLocation)?.tap()
  }

  /// Presses and holds the control that says `text`, as for its menu.
  func hold(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    control(text, sourceLocation: sourceLocation)?.press(forDuration: 1)
  }

  /// Taps the empty field that says `field` and types `text` into it, until it shows just that.
  func type(
    _ text: String, into field: String, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    guard !hasFailed else { return }
    guard let element = control(field, among: Self.fieldTypes, sourceLocation: sourceLocation)
    else { return }
    element.tap()
    guard waitUntil({ (element.value(forKey: "hasKeyboardFocus") as? Bool) == true }) else {
      return fail(
        "Tapping \"\(field)\" didn't let me type into it.", sourceLocation: sourceLocation)
    }
    // A field that formats what's typed, as an amount does, can drop keys that come while it
    // redraws, or take them late, so typing checks the field shows what was typed, and types it
    // again if not. A field found by its placeholder can't be found by it once it has text, so
    // this looks at whichever field has the keyboard.
    let focused = app.descendants(matching: element.elementType)
      .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
    func shows(_ text: some StringProtocol) -> Bool {
      Self.typed(focused.value as? String ?? "") == Self.typed(String(text))
    }
    element.typeText(text)
    if waitUntil({ shows(text) }, for: Self.keyTimeout) { return }
    // Keys that came late can land while the field is cleared, so it's cleared until it stays
    // empty, showing at most its placeholder.
    _ = waitUntil(
      {
        let shown = focused.value as? String ?? ""
        guard !shows(""), shown != focused.placeholderValue else { return true }
        focused.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count))
        return false
      }, for: Self.keyTimeout)
    // Typed again, it goes a key at a time, since a key repeated quickly can drop the same way twice.
    for end in text.indices {
      focused.typeText(String(text[end]))
      _ = waitUntil({ shows(text[...end]) }, for: Self.keyTimeout)
    }
    guard shows(text) else {
      let value = focused.value as? String ?? ""
      return fail(
        "Typing \"\(text)\" into \"\(field)\" left it showing \"\(value)\".",
        sourceLocation: sourceLocation)
    }
  }

  /// Answers the system's request to allow something, such as adding to Photos, whose question
  /// says `request`, with Allow.
  func allow(_ request: String, sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    let alert = springboard.alerts.containing(
      NSPredicate(format: "label CONTAINS %@", request)
    ).firstMatch
    guard alert.waitForExistence(timeout: Self.timeout) else {
      return fail("The system never asked to \"\(request)\".", sourceLocation: sourceLocation)
    }
    alert.buttons["Allow"].tap()
  }

  /// Opens the Photos app, where the steps that follow look, past what's new in it the first
  /// time it opens.
  func openPhotos(sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    app = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
    app.activate()
    let welcome = app.buttons["Continue"]
    let library = app.buttons["Library"]
    guard waitUntil({ welcome.exists || library.exists }) else {
      return fail("Photos never opened.", sourceLocation: sourceLocation)
    }
    if welcome.exists { welcome.tap() }
  }

  /// Scrolls down until something on screen says `text`, as a person looks further down a list.
  func scroll(to text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    for _ in 0..<Self.maximumScrolls {
      if screen.contains(where: { $0.says(text) }) { return }
      app.swipeUp(velocity: .slow)
    }
    if !screen.contains(where: { $0.says(text) }) {
      fail("Scrolling down never showed \"\(text)\".", sourceLocation: sourceLocation)
    }
  }

  /// Scrolls down until the list ends, as a person checks there's nothing more below.
  func scrollToEnd() {
    guard !hasFailed else { return }
    var previous: [String] = []
    for _ in 0..<Self.maximumScrolls {
      let current = screen.map(\.description)
      if current == previous { return }
      previous = current
      app.swipeUp()
    }
  }

  /// Goes back a screen, as the button at the top left does.
  func goBack(sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    let back = app.navigationBars.buttons["BackButton"].firstMatch
    guard back.waitForExistence(timeout: Self.timeout) else {
      return fail("There's no back button.", sourceLocation: sourceLocation)
    }
    back.tap()
  }

  /// Waits until something on screen says `text`, in its label or its value.
  func see(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    guard waitUntil({ self.screen.contains { $0.says(text) } }) else {
      return fail("Nothing on screen says \"\(text)\".", sourceLocation: sourceLocation)
    }
  }

  /// Waits until `count` things on screen are each named one of `names`, for when what they're
  /// named depends on when the step runs, such as photos named for when they were added.
  func see(
    _ count: Int, namedOneOf names: [String], sourceLocation: SourceLocation = #_sourceLocation
  ) {
    guard !hasFailed else { return }
    guard waitUntil({ self.screen.count { names.contains($0.label) } == count }) else {
      let quoted = names.map { "\"\($0)\"" }.joined(separator: " or ")
      return fail(
        "\(count) things on screen aren't named \(quoted).", sourceLocation: sourceLocation)
    }
  }

  /// Waits until what says `text` shows `value`, such as a person's share beside their name.
  func see(
    _ text: String, showing value: String, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    guard !hasFailed else { return }
    guard waitUntil({ self.screen.contains { $0.label == text && $0.value.contains(value) } })
    else {
      return fail(
        "Nothing that says \"\(text)\" shows \"\(value)\".", sourceLocation: sourceLocation)
    }
  }

  /// Waits until nothing on screen says `text`.
  func dontSee(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
    guard !hasFailed else { return }
    guard waitUntil({ !self.screen.contains { $0.says(text) } }) else {
      return fail("Something on screen still says \"\(text)\".", sourceLocation: sourceLocation)
    }
  }

  // MARK: Finding

  /// How long a step waits for the screen to show what it needs. The system's own screens, such
  /// as the share sheet, can take most of it the first time they open on a busy Mac.
  private static let timeout: TimeInterval = 20
  /// What typing `text` leaves in a field, however the field writes it: its letters and digits,
  /// without leading zeros, so typing "1250" into an amount shows "$12.50".
  private static func typed(_ text: String) -> String {
    String(text.filter { $0.isLetter || $0.isNumber }.drop { $0 == "0" })
  }

  /// How long what's typed into a field has to show up there.
  private static let keyTimeout: TimeInterval = 2
  /// How many screens down `scroll(to:)` looks.
  private static let maximumScrolls = 8
  /// How many free reads someone gets, as `ReadingAccess.freeReadLimit` says.
  private static let freeReadLimit = 5

  /// The kinds of element a person can act on. Anything else only labels them.
  private static let controlTypes: [XCUIElement.ElementType] = [
    .button, .cell, .link, .menuItem, .textField, .secureTextField, .searchField, .textView,
    .switch, .toggle, .slider, .stepper, .segmentedControl, .tab, .pickerWheel,
  ]

  /// The kinds of element a person types into.
  private static let fieldTypes: [XCUIElement.ElementType] = [
    .textField, .secureTextField, .searchField, .textView,
  ]

  /// The one enabled control that says `text`, once it's on screen. A label that is exactly
  /// `text` comes first, then a field's placeholder, then a label that starts with it. When more
  /// than one control says it, only those a person could tap now count.
  private func control(
    _ text: String,
    among types: [XCUIElement.ElementType] = controlTypes,
    sourceLocation: SourceLocation
  ) -> XCUIElement? {
    let controls = app.descendants(matching: .any).matching(
      NSPredicate(format: "elementType IN %@", types.map(\.rawValue)))
    let queries = [
      NSPredicate(format: "label == %@ OR identifier == %@", text, text),
      NSPredicate(format: "placeholderValue == %@", text),
      NSPredicate(format: "label BEGINSWITH %@", "\(text), "),
    ].map(controls.matching)
    // Several controls can say the same thing while the screen changes, as a sheet's keyboard
    // goes away, so this waits for just one.
    var matches: [XCUIElement] = []
    let found = waitUntil {
      guard let query = queries.first(where: { $0.count > 0 }) else { return false }
      matches = query.allElementsBoundByIndex
      if matches.count > 1 { matches = matches.filter(\.isHittable) }
      return matches.count == 1 && matches[0].isEnabled
    }
    guard found else {
      if matches.isEmpty {
        fail("Nothing on screen to tap says \"\(text)\".", sourceLocation: sourceLocation)
      } else if matches.count == 1 {
        fail("\"\(text)\" never became enabled.", sourceLocation: sourceLocation)
      } else {
        let names = matches.map { "  \($0.label)" }.joined(separator: "\n")
        fail(
          "\"\(text)\" names \(matches.count) controls:\n\(names)", sourceLocation: sourceLocation)
      }
      return nil
    }
    // A control still moving into place, as a field just added scrolls or a sheet rises with the
    // keyboard, misses what's aimed at where it was, so steps act on it once it's still.
    let control = matches[0]
    var frame = CGRect.null
    _ = waitUntil(
      {
        let now = control.frame
        defer { frame = now }
        return now == frame
      }, every: 0.05)
    return control
  }

  /// Checks `condition` every `interval` until it holds, for up to `timeout`.
  private func waitUntil(
    _ condition: () -> Bool, for timeout: TimeInterval = Story.timeout,
    every interval: TimeInterval = 0.2
  ) -> Bool {
    let deadline = Date.now.addingTimeInterval(timeout)
    while !condition() {
      guard Date.now < deadline else { return false }
      RunLoop.current.run(until: .now.addingTimeInterval(interval))
    }
    return true
  }

  /// Every element on screen that says something, in reading order.
  private var screen: [ScreenElement] {
    guard let root = try? app.snapshot() else { return [] }
    let bounds = root.frame
    var elements: [ScreenElement] = []
    func visit(_ snapshot: any XCUIElementSnapshot) {
      // The keyboard's keys say nothing about the app, and steps type rather than tap them.
      guard snapshot.elementType != .keyboard else { return }
      let element = ScreenElement(snapshot)
      if !element.isEmpty, bounds.intersects(snapshot.frame) { elements.append(element) }
      // A control reads its parts as one label, so they aren't listed apart from it. One that
      // says nothing, such as a list's cell, only holds them.
      guard element.isEmpty || !Self.controlTypes.contains(snapshot.elementType) else { return }
      snapshot.children.forEach(visit)
    }
    root.children.forEach(visit)
    for alert in springboard.alerts.allElementsBoundByIndex {
      if let snapshot = try? alert.snapshot() { visit(snapshot) }
    }
    return elements
  }

  // MARK: Failing

  /// Fails the story at the step at `sourceLocation`, listing what was on screen and saving a
  /// screenshot to `.build/e2e/`. The steps after it do nothing.
  private func fail(_ message: String, sourceLocation: SourceLocation) {
    hasFailed = true
    let screenshot = app.screenshot().pngRepresentation
    Attachment.record(screenshot, named: "screen.png")
    let path = failureScreenshot
    try? FileManager.default.createDirectory(
      at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? screenshot.write(to: path)
    let lines = screen.map { "  \($0)" }.joined(separator: "\n")
    Issue.record(
      "\(message)\nOn screen:\n\(lines)\nScreenshot: \(path.path)", sourceLocation: sourceLocation)
  }

  /// Where a failing test saves its screen, as `.build/e2e/Story-somethingHolds.png`.
  private var failureScreenshot: URL {
    let test = Test.current?.name.replacing("()", with: "") ?? "unknown"
    return Self.repository.appending(path: ".build/e2e/\(Self.self)-\(test).png")
  }

  // MARK: Files

  /// `Tests/Stories`, which holds the read fixtures.
  private static let stories = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
  private static let repository = stories.deletingLastPathComponent().deletingLastPathComponent()
  /// The photo Import picks, in place of the photo library.
  private static let photo = "Assets/Receipts/example-receipt.jpg"
}

/// An element as a person reads it: its role, what it says, and its value.
private struct ScreenElement: CustomStringConvertible {
  let role: XCUIElement.ElementType
  let label: String
  let value: String

  init(_ snapshot: any XCUIElementSnapshot) {
    role = snapshot.elementType
    label = snapshot.label
    let value = (snapshot.value as? String) ?? ""
    self.value = value == label ? "" : value
  }

  /// Whether it says nothing a person reads. Scroll bars only say where a list is scrolled to.
  var isEmpty: Bool {
    (label.isEmpty && value.isEmpty) || label.contains("scroll bar")
  }

  func says(_ text: String) -> Bool {
    label.contains(text) || value.contains(text)
  }

  var description: String {
    let name = Self.roles[role] ?? "element"
    let padding = String(repeating: " ", count: max(1, 12 - name.count))
    return name + padding + label + (value.isEmpty ? "" : "  = \(value)")
  }

  private static let roles: [XCUIElement.ElementType: String] = [
    .button: "button", .cell: "cell", .link: "link", .menuItem: "menu-item",
    .textField: "text-field", .secureTextField: "secure-field", .searchField: "search-field",
    .textView: "text-view", .switch: "switch", .toggle: "toggle", .slider: "slider",
    .stepper: "stepper", .segmentedControl: "segmented", .tab: "tab", .staticText: "text",
    .image: "image", .navigationBar: "nav-bar", .alert: "alert", .other: "group",
  ]
}
