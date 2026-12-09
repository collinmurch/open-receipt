import Foundation
import ReceiptKit

@main
struct ReceiptLab {
  static func main() async {
    var args = Array(CommandLine.arguments.dropFirst())
    guard args.first == "run" else {
      printUsage()
      exit(args.first == "help" || args.first == "--help" ? 0 : 64)
    }
    args.removeFirst()
    await run(args)
  }

  private static func run(_ rawArgs: [String]) async {
    var format: ReportFormat = .text
    var root = "Fixtures/Receipts"
    var cache = ".build/receiptlab-cache"
    var cachedOnly = false
    var quiet = false
    var live = false
    var configuration = ReceiptParserConfiguration.standard
    var positional: [String] = []
    var iterator = rawArgs.makeIterator()
    while let argument = iterator.next() {
      switch argument {
      case "--format": format = parseFormat(iterator.next())
      case "--root": root = required(iterator.next(), flag: "--root")
      case "--cache": cache = required(iterator.next(), flag: "--cache")
      case "--cached": cachedOnly = true
      case "--quiet": quiet = true
      case "--live": live = true
      case "--reasoning": configuration.reasoningLevel = parseReasoning(iterator.next())
      case "--max-pixels": configuration.maxPixelDimension = parsePixels(iterator.next())
      default: positional.append(argument)
      }
    }
    guard positional.count <= 1 else {
      printUsage()
      exit(64)
    }

    let inputURL = input(positional.first, root: URL(filePath: root, directoryHint: .isDirectory))
    let printer = live ? LivePreviewPrinter() : nil
    let runner = ReceiptLabRunner(
      cacheDirectory: URL(filePath: cache, directoryHint: .isDirectory),
      cachedOnly: cachedOnly,
      configuration: configuration,
      model: .privateCloudCompute,
      onPreview: { preview in printer?.print(preview) })
    if !cachedOnly, let refusal = refusal(for: runner.model.status()) {
      usageError(refusal, status: 69)
    }
    if format == .text && !quiet {
      write(
        ReceiptLabReporter.header(
          inputPath: inputURL.path, variant: configuration.variantDescription))
    }
    do {
      let report = try await runner.run(at: inputURL) { count in
        guard !quiet else { return }
        writeError(plan(reading: count, cachedOnly: cachedOnly, status: runner.model.status()))
      } onFixture: { fixture, index, total in
        printer?.finish()
        guard !quiet else { return }
        switch format {
        case .text: write(ReceiptLabReporter.fixture(fixture, index: index, total: total))
        case .summary: write(ReceiptLabReporter.summaryLine(fixture))
        case .json: break
        }
      }
      write(
        format == .json ? ReceiptLabReporter.json(report) + "\n" : ReceiptLabReporter.footer(report)
      )
      if report.fixtures.contains(where: { $0.parseError != nil || $0.evaluation?.passed == false })
      {
        exit(1)
      }
    } catch {
      writeError("Error: \(error.localizedDescription)\n")
      exit(1)
    }
  }

  /// Why a live run can't start, when PCC can't answer it.
  private static func refusal(for status: ReceiptModelStatus) -> String? {
    switch status {
    case .limitReached(let resetDate, _):
      let until = resetDate.map { " until \($0.formatted(date: .abbreviated, time: .shortened))" }
      return "PCC has reached its quota\(until ?? ""). Replay recorded reads with cached=1."
    case .unavailable(let reason):
      return "PCC is unavailable: \(reason)"
    case .available, .approachingLimit:
      return nil
    }
  }

  /// What a run is about to do, so a reader can weigh its time and quota before it finishes.
  private static func plan(reading count: Int, cachedOnly: Bool, status: ReceiptModelStatus)
    -> String
  {
    let reads = count == 1 ? "1 read" : "\(count) reads"
    guard !cachedOnly else { return "Replaying \(reads) from recordings.\n" }
    let quota =
      if case .approachingLimit = status { "is approaching its quota" } else {
        "is within its quota"
      }
    return "Making \(reads) live through PCC, which \(quota).\n"
  }

  /// What `argument` names: a path, a fixture or folder under `root`, or `name/n`, the sample of
  /// fixture `name` whose file is called `n`. Every fixture under `root` when it's `nil`.
  private static func input(_ argument: String?, root: URL) -> URL {
    guard let argument else { return root }
    let fileManager = FileManager.default
    for url in [URL(filePath: argument), root.appending(path: argument)]
    where fileManager.fileExists(atPath: url.path) {
      return url
    }
    let name = (argument as NSString).deletingLastPathComponent
    let sample = (argument as NSString).lastPathComponent
    let samples = root.appending(path: name).appending(path: "fixtures")
    let files = (try? fileManager.contentsOfDirectory(at: samples, includingPropertiesForKeys: nil))
    let matches = (files ?? []).filter { $0.deletingPathExtension().lastPathComponent == sample }
    guard matches.count == 1 else {
      usageError(
        matches.isEmpty ? "Not found: \(argument)" : "More than one fixture matches: \(argument)")
    }
    return matches[0]
  }

  private static func parseFormat(_ raw: String?) -> ReportFormat {
    guard let raw, let format = ReportFormat(rawValue: raw.lowercased()) else {
      usageError("Invalid/missing value for --format")
    }
    return format
  }

  private static func parseReasoning(_ raw: String?) -> ReceiptParserConfiguration.ReasoningLevel {
    guard let raw, let level = ReceiptParserConfiguration.ReasoningLevel(rawValue: raw) else {
      usageError("Invalid/missing value for --reasoning (\(reasoningLevels(separator: ", ")))")
    }
    return level
  }

  private static func parsePixels(_ raw: String?) -> Int {
    guard let raw, let pixels = Int(raw), pixels > 0 else {
      usageError("Invalid/missing value for --max-pixels")
    }
    return pixels
  }

  private static func required(_ raw: String?, flag: String) -> String {
    guard let raw, !raw.isEmpty else {
      usageError("Missing value for \(flag)")
    }
    return raw
  }

  private static func reasoningLevels(separator: String) -> String {
    ReceiptParserConfiguration.ReasoningLevel.allCases.map(\.rawValue).joined(separator: separator)
  }

  private static func usageError(_ message: String, status: Int32 = 64) -> Never {
    writeError("\(message)\n")
    exit(status)
  }

  private static func writeError(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
  }

  private static func write(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
  }

  private static func printUsage() {
    let text = """
      ReceiptLab — multimodal receipt evaluation

      USAGE
        ReceiptLab run [<fixture|fixture/n|path>] [--root <fixtures>]
                       [--format text|json|summary] [--cached] [--quiet] [--live]
                       [--reasoning \(reasoningLevels(separator: "|"))] [--max-pixels N]

      Prefer `make receipts` over invoking this binary directly.
      """
    write(text + "\n")
  }
}
