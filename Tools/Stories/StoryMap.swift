// Which stories run which lines of the app, so `make e2e` runs only the stories a change reaches.
// Every run keeps the map up to date, so nothing has to be measured separately.
//
//   story-map begin <map> <e2e> <simulators> [all | <story>[/<test>]]
//       Notes the watched files as this run tests them, empties <e2e>'s coverage and results for
//       the run, and prints the `-only-testing:` arguments for the stories a change since the
//       last run reaches, saying why each one runs: a line for each simulator, which share the
//       stories by how long each took before. It prints nothing when no story needs to. `all` runs
//       every story, and a story's name runs that one.
//   story-map finish <map> <e2e> <derived data>
//       Lists the run's failures from <e2e>/results.xcresult, and takes in the lines each story
//       that passed ran, as the app counted them in <e2e>/coverage/<Story>/. Then moves what the
//       rest ran to where those lines are now, and remembers the stories the change reached that
//       didn't pass, so the next run runs them.
//
// A change picks the stories that ran a line it touches, and any it reaches some other way: a
// story's own file, a read fixture it names, or the stories' shared support. A change to a line
// nothing runs, such as a comment or a declaration, picks every story that ran some of that file.
// Anything the map can't place, such as a new source file or an asset, picks every story, which
// also measures it. Without a map, every story runs.

import Foundation

/// The files whose changes can change what a story sees, relative to the repository.
let watched = ["App", "Sources", "Tests/Stories", "project.yml", "Assets/Receipts"]
/// Files every story depends on, so a change to one runs them all.
let shared = [
  "App/StoryLaunch.swift", "Tests/Stories/Support/", "project.yml", "Assets/Receipts/",
]

struct StoryMap: Codable {
  struct File: Codable {
    /// The lines that compile to code, as ranges.
    var executable: [ClosedRange<Int>] = []
    /// The lines each story ran, as ranges.
    var ranBy: [String: [ClosedRange<Int>]] = [:]
  }

  var stories: Set<String> = []
  var files: [String: File] = [:]
  /// How long each story took when it last passed, in seconds.
  var seconds: [String: Double] = [:]
  /// Stories a change reached that haven't passed since, which run until they do.
  var pending: Set<String> = []
}

/// Where a run's app writes its counts, and where its results go.
struct Run {
  let folder: URL

  var coverage: URL { folder.appending(path: "coverage") }
  var results: URL { folder.appending(path: "results.xcresult") }
}

/// Where a map keeps what it knows.
struct Paths {
  let map: URL

  var document: URL { map.appending(path: "map.json") }
  /// The watched files as the map's lines describe them.
  var baseline: URL { map.appending(path: "baseline") }
  /// The watched files as the run under way tests them.
  var next: URL { map.appending(path: "next") }
  /// The stories the change the run under way tests reaches.
  var reached: URL { map.appending(path: "reached.json") }
}

// MARK: Beginning a run

func begin(_ paths: Paths, e2e: Run, root: URL) throws -> Selection {
  try? FileManager.default.removeItem(at: e2e.coverage)
  try? FileManager.default.removeItem(at: e2e.results)
  try? FileManager.default.removeItem(at: paths.next)
  for path in try watchedFiles(in: root) {
    let copy = paths.next.appending(path: path)
    try FileManager.default.createDirectory(
      at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: root.appending(path: path), to: copy)
  }
  let selection = try select(paths, root: root)
  let reached =
    selection.all == nil ? Set(selection.stories.keys) : Set(try storyClasses(in: root))
  try JSONEncoder().encode(reached).write(to: paths.reached)
  return selection
}

/// The stories a change picks, each with why.
struct Selection {
  var all: String?
  var stories: [String: String] = [:]

  mutating func runAll(because reason: String) {
    if all == nil { all = reason }
  }

  mutating func run(_ story: String, because reason: String) {
    if stories[story] == nil { stories[story] = reason }
  }
}

func select(_ paths: Paths, root: URL) throws -> Selection {
  var selection = Selection()
  guard let map = try? load(paths) else {
    selection.runAll(because: "no run has measured which lines each one runs yet")
    return selection
  }
  let stories = try storyClasses(in: root)
  for story in stories where map.pending.contains(story) {
    selection.run(story, because: "a change reached it, and it hasn't passed since")
  }
  let now = Set(try watchedFiles(in: root))
  let then = Set(try watchedFiles(in: paths.baseline))
  for path in now.union(then).sorted() {
    let current = root.appending(path: path)
    let old = paths.baseline.appending(path: path)
    guard !FileManager.default.contentsEqual(atPath: current.path, andPath: old.path)
    else { continue }

    if let prefix = shared.first(where: { path.hasPrefix($0) }) {
      selection.runAll(because: "\(path) changed, which every story uses (\(prefix))")
    } else if path.hasPrefix("Tests/Stories/Reads/") {
      let name = URL(filePath: path).deletingPathExtension().lastPathComponent
      for story in try storiesReading(name, in: root) {
        selection.run(story, because: "it reads \(path), which changed")
      }
    } else if path.hasPrefix("Tests/Stories/"), path.hasSuffix("Story.swift") {
      let story = URL(filePath: path).deletingPathExtension().lastPathComponent
      if now.contains(path) { selection.run(story, because: "\(path) changed") }
    } else if let file = map.files[path], then.contains(path), now.contains(path) {
      let changed = try Diff(from: old, to: current).changedLines.sorted()
      for (story, ran) in file.ranBy.sorted(by: { $0.key < $1.key }) {
        if let line = changed.first(where: { ran.includes($0) }) {
          selection.run(story, because: "\(path):\(line) changed, which it ran")
        }
      }
      if !changed.contains(where: { file.executable.includes($0) }) {
        for story in file.ranBy.keys.sorted() {
          selection.run(story, because: "\(path) changed outside its code, and it ran that file")
        }
      }
    } else if path.hasSuffix(".swift") || !path.hasPrefix("Tests/") {
      selection.runAll(because: "\(path) changed, and no run has measured which stories reach it")
    }
  }
  for story in stories where !map.stories.contains(story) {
    selection.run(story, because: "no run has measured which lines it runs yet")
  }
  return selection
}

// MARK: Finishing a run

func finish(_ paths: Paths, e2e: Run, derived: URL) throws {
  let durations = try report(e2e.results)
  let passed = Set(durations.keys)
  let app = derived.appending(path: "Build/Products/Debug-iphonesimulator/open-receipt.app")
  let binaries = [
    app.appending(path: "open-receipt.debug.dylib"),
    app.appending(path: "Frameworks/ReceiptKit.framework/ReceiptKit"),
    app.appending(path: "Frameworks/SplitKit.framework/SplitKit"),
  ].map(\.path)
  var map = (try? load(paths)) ?? StoryMap()
  let reached =
    (try? JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: paths.reached))) ?? []

  // Lines move as files change, so what each story ran moves with them. A changed line is
  // dropped, since the stories that ran it were picked, and they're measured again.
  let now = Set(try watchedFiles(in: paths.next))
  let stories = Set(try storyClasses(in: root))
  for (path, file) in map.files {
    guard now.contains(path) else {
      map.files[path] = nil
      continue
    }
    let old = paths.baseline.appending(path: path)
    let new = paths.next.appending(path: path)
    guard FileManager.default.fileExists(atPath: old.path),
      !FileManager.default.contentsEqual(atPath: old.path, andPath: new.path)
    else { continue }
    let diff = try Diff(from: old, to: new)
    map.files[path] = StoryMap.File(
      executable: diff.moving(file.executable),
      ranBy: file.ranBy.mapValues(diff.moving))
  }

  for story in passed.sorted() {
    let counts =
      (try? FileManager.default.contentsOfDirectory(
        at: e2e.coverage.appending(path: story), includingPropertiesForKeys: nil)) ?? []
    guard !counts.isEmpty else { continue }
    let lines = try ranLines(counts: counts, binaries: binaries)
    for path in map.files.keys { map.files[path]?.ranBy[story] = nil }
    for (path, file) in lines {
      map.files[path, default: StoryMap.File()].executable = ranges(of: file.executable)
      if !file.ran.isEmpty { map.files[path]?.ranBy[story] = ranges(of: file.ran) }
    }
    map.stories.insert(story)
  }
  map.seconds.merge(durations) { $1 }
  // A story that was renamed or deleted is forgotten, since it can't run again to pass.
  map.seconds = map.seconds.filter { stories.contains($0.key) }
  map.stories.formIntersection(stories)
  map.pending = map.pending.union(reached).subtracting(passed).intersection(stories)

  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys]
  try encoder.encode(map).write(to: paths.document)
  try? FileManager.default.removeItem(at: paths.baseline)
  try FileManager.default.moveItem(at: paths.next, to: paths.baseline)
  try? FileManager.default.removeItem(at: paths.reached)
}

/// A result bundle's tests, as `xcresulttool get test-results tests` gives them.
struct TestNode: Decodable {
  struct Location: Decodable {
    let filePath: String
    let lineNumber: Int
  }

  let nodeType: String
  let name: String
  var nodeIdentifier: String?
  var result: String?
  var durationInSeconds: Double?
  var sourceLocation: Location?
  var children: [TestNode]?

  var all: [TestNode] { [self] + (children ?? []).flatMap(\.all) }
  var cases: [TestNode] { (children ?? []).filter { $0.nodeType == "Test Case" } }
}

/// Lists each failed test with its failing steps, and the count, and returns the stories whose
/// every test ran and passed, with how many seconds each took.
func report(_ results: URL) throws -> [String: Double] {
  guard FileManager.default.fileExists(atPath: results.path) else { return [:] }
  let tree = try run(
    "/usr/bin/xcrun", ["xcresulttool", "get", "test-results", "tests", "--path", results.path])
  struct Tests: Decodable { let testNodes: [TestNode] }
  let all = try JSONDecoder().decode(Tests.self, from: Data(tree.utf8)).testNodes.flatMap(\.all)

  let cases = all.filter { $0.nodeType == "Test Case" }
  for test in cases where test.result == "Failed" {
    let name = test.nodeIdentifier ?? test.name
    print("\n\(name.hasSuffix("()") ? String(name.dropLast(2)) : name) failed")
    // Results merged from several simulators hold each failure under the device it ran on.
    for failure in test.all where failure.nodeType == "Failure Message" {
      if let location = failure.sourceLocation {
        let path = relativePath(location.filePath) ?? location.filePath
        print("  at \(path):\(location.lineNumber)")
      }
      let message =
        failure.name.hasPrefix("Issue recorded: ")
        ? String(failure.name.dropFirst("Issue recorded: ".count)) : failure.name
      let lines = message.split(separator: "\n", omittingEmptySubsequences: false)
      print(lines.map { "  " + $0 }.joined(separator: "\n"))
    }
  }
  let failed = cases.count { $0.result == "Failed" }
  print("Ran \(cases.count) test\(cases.count == 1 ? "" : "s"), \(failed) failed.")

  // A story passed when every test it has ran and passed, not just the one `only=` picked.
  let passed = all.filter { suite in
    guard suite.nodeType == "Test Suite", !suite.cases.isEmpty,
      suite.cases.allSatisfy({ $0.result == "Passed" })
    else { return false }
    return suite.cases.count == (try? testCount(of: suite.name, in: root))
  }
  return Dictionary(
    passed.map { ($0.name, $0.cases.reduce(0) { $0 + ($1.durationInSeconds ?? 0) }) },
    uniquingKeysWith: +)
}

/// How many tests a story has.
func testCount(of story: String, in root: URL) throws -> Int {
  try String(contentsOf: root.appending(path: "Tests/Stories/\(story).swift"), encoding: .utf8)
    .matches(of: #/@Test func \w+\(/#).count
}

func load(_ paths: Paths) throws -> StoryMap {
  try JSONDecoder().decode(StoryMap.self, from: Data(contentsOf: paths.document))
}

/// The lines in each file of the repository that compile to code, and those the counts say ran.
func ranLines(counts: [URL], binaries: [String]) throws -> [String: (
  executable: [Int], ran: [Int]
)] {
  let merged = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).profdata")
  defer { try? FileManager.default.removeItem(at: merged) }
  _ = try run(
    "/usr/bin/xcrun",
    ["llvm-profdata", "merge", "-sparse", "-o", merged.path] + counts.map(\.path))
  var export = ["llvm-cov", "export", "-format=lcov", "-instr-profile", merged.path]
  for (index, binary) in binaries.enumerated() {
    export += index == 0 ? [binary] : ["-object", binary]
  }
  let report = try run("/usr/bin/xcrun", export)

  var lines: [String: (executable: [Int], ran: [Int])] = [:]
  var path: String?
  for line in report.split(separator: "\n") {
    if line.hasPrefix("SF:") {
      path = relativePath(String(line.dropFirst(3)))
    } else if line.hasPrefix("DA:"), let path {
      let fields = line.dropFirst(3).split(separator: ",")
      guard fields.count >= 2, let number = Int(fields[0]), let count = Int(fields[1]) else {
        continue
      }
      lines[path, default: ([], [])].executable.append(number)
      if count > 0 { lines[path, default: ([], [])].ran.append(number) }
    }
  }
  return lines
}

/// `path` relative to the repository, or nil when it's outside it.
func relativePath(_ path: String) -> String? {
  let prefix = root.standardizedFileURL.path + "/"
  let path = URL(filePath: path).standardizedFileURL.path
  return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
}

func ranges(of lines: [Int]) -> [ClosedRange<Int>] {
  Set(lines).sorted().reduce(into: []) { ranges, line in
    if let last = ranges.last, last.upperBound + 1 == line {
      ranges[ranges.count - 1] = last.lowerBound...line
    } else {
      ranges.append(line...line)
    }
  }
}

extension [ClosedRange<Int>] {
  func includes(_ line: Int) -> Bool {
    contains { $0.contains(line) }
  }
}

// MARK: Diffs

/// How a file changed, as git's hunks say.
struct Diff {
  struct Hunk {
    /// The first line of the old file it touches, or for lines only added, the one before them.
    let start: Int
    let removed: Int
    let added: Int
  }

  let hunks: [Hunk]

  init(from old: URL, to new: URL) throws {
    let diff = try run(
      "/usr/bin/git", ["diff", "--no-index", "--no-color", "-U0", old.path, new.path])
    let header = #/^@@ -(\d+)(?:,(\d+))? \+\d+(?:,(\d+))? @@/#
    hunks = diff.split(separator: "\n").compactMap { line in
      guard let match = line.firstMatch(of: header), let start = Int(match.1) else { return nil }
      return Hunk(
        start: start, removed: match.2.flatMap { Int($0) } ?? 1,
        added: match.3.flatMap { Int($0) } ?? 1)
    }
  }

  /// The old file's lines a change touched: those removed or replaced, and for lines only added,
  /// the ones on either side of where they went.
  var changedLines: Set<Int> {
    hunks.reduce(into: []) { lines, hunk in
      if hunk.removed == 0 {
        lines.formUnion([hunk.start, hunk.start + 1])
      } else {
        lines.formUnion(hunk.start..<(hunk.start + hunk.removed))
      }
    }
  }

  /// Where an old line is in the new file, or nil if the change removed or replaced it.
  func moving(_ line: Int) -> Int? {
    var offset = 0
    for hunk in hunks {
      // Lines only added go after `start`, and replaced ones start at it.
      let firstMoved = hunk.removed == 0 ? hunk.start + 1 : hunk.start
      if line < firstMoved { break }
      if line < hunk.start + hunk.removed { return nil }
      offset += hunk.added - hunk.removed
    }
    return line + offset
  }

  func moving(_ spans: [ClosedRange<Int>]) -> [ClosedRange<Int>] {
    ranges(of: spans.flatMap { $0 }.compactMap(moving))
  }
}

// MARK: Files

/// The watched files under `root`, relative to it. In the repository, that leaves out what git
/// ignores. A copy of them counts everything in it.
func watchedFiles(in root: URL) throws -> [String] {
  if FileManager.default.fileExists(atPath: root.appending(path: ".git").path) {
    let listed = try run(
      "/usr/bin/git",
      ["-C", root.path, "ls-files", "--cached", "--others", "--exclude-standard", "--"] + watched)
    return listed.split(separator: "\n").map(String.init).filter {
      FileManager.default.fileExists(atPath: root.appending(path: $0).path)
    }
  }
  guard let walk = FileManager.default.enumerator(atPath: root.path) else { return [] }
  return walk.compactMap { $0 as? String }.filter { path in
    var isDirectory: ObjCBool = false
    let file = root.appending(path: path).path
    FileManager.default.fileExists(atPath: file, isDirectory: &isDirectory)
    return !isDirectory.boolValue
  }
}

func storiesReading(_ fixture: String, in root: URL) throws -> [String] {
  try storyClasses(in: root).filter { story in
    let source = try String(
      contentsOf: root.appending(path: "Tests/Stories/\(story).swift"), encoding: .utf8)
    return source.contains("\"\(fixture)\"")
  }
}

func storyClasses(in root: URL) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Tests/Stories").path)
    .filter { $0.hasSuffix("Story.swift") }
    .map { String($0.dropLast(".swift".count)) }
    .sorted()
}

func run(_ executable: String, _ arguments: [String]) throws -> String {
  let process = Process()
  process.executableURL = URL(filePath: executable)
  process.arguments = arguments
  let output = Pipe()
  process.standardOutput = output
  try process.run()
  let data = output.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return String(decoding: data, as: UTF8.self)
}

// MARK: Main

/// The `-only-testing:` arguments for each of `simulators`, which share `tests`, each a story or
/// one of its tests, so that each finishes at about the same time as the others, going by how long
/// each story took before. A story's tests stay on one simulator, since a story passes only when
/// every test it has passes in one run.
func shares(
  of tests: [String], among simulators: Int, taking seconds: [String: Double], in root: URL
) -> [String] {
  let typical = 20.0
  let sized = tests.map { test in
    let count = test.contains("/") ? 1 : (try? testCount(of: test, in: root)) ?? 1
    return (test: test, size: seconds[test] ?? Double(count) * typical)
  }
  var shares = Array(repeating: (size: 0.0, tests: [String]()), count: max(1, simulators))
  for (test, size) in sized.sorted(by: { ($0.size, $1.test) > ($1.size, $0.test) }) {
    guard let smallest = shares.indices.min(by: { shares[$0].size < shares[$1].size }) else {
      continue
    }
    shares[smallest].size += size
    shares[smallest].tests.append(test)
  }
  return shares.filter { !$0.tests.isEmpty }.map { share in
    share.tests.map { "-only-testing:Stories/\($0)" }.joined(separator: " ")
  }
}

func explain(_ line: String) {
  FileHandle.standardError.write(Data((line + "\n").utf8))
}

func usage() -> Never {
  explain(
    """
    usage: story-map begin <map> <e2e> <simulators> [all | <story>[/<test>]]
           story-map finish <map> <e2e> <derived data>
    """)
  exit(2)
}

let root = URL(filePath: FileManager.default.currentDirectoryPath)
func url(_ path: String) -> URL {
  path.hasPrefix("/") ? URL(filePath: path) : root.appending(path: path)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 3 else { usage() }
let paths = Paths(map: url(arguments[1]))
let e2e = Run(folder: url(arguments[2]))
try FileManager.default.createDirectory(at: paths.map, withIntermediateDirectories: true)
switch arguments[0] {
case "begin":
  guard (4...5).contains(arguments.count), let simulators = Int(arguments[3]) else { usage() }
  let selection = try begin(paths, e2e: e2e, root: root)
  let picked = arguments.count == 5 ? arguments[4] : nil
  var tests: [String] = []
  if picked == "all" {
    tests = try storyClasses(in: root)
  } else if let picked {
    // Xcode names a test by its function, parentheses and all.
    tests = [picked.contains("/") && !picked.hasSuffix(")") ? "\(picked)()" : picked]
  } else if let reason = selection.all {
    explain("Every story, since \(reason).")
    tests = try storyClasses(in: root)
  } else if selection.stories.isEmpty {
    explain("No story reaches what changed since the last run. all=1 runs every one.")
  } else {
    for (story, reason) in selection.stories.sorted(by: { $0.key < $1.key }) {
      explain("\(story), since \(reason).")
      tests.append(story)
    }
  }
  let seconds = (try? load(paths))?.seconds ?? [:]
  for share in shares(of: tests, among: simulators, taking: seconds, in: root) { print(share) }
case "finish":
  guard arguments.count == 4 else { usage() }
  try finish(paths, e2e: e2e, derived: url(arguments[3]))
default:
  usage()
}
