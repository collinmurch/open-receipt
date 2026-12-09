import Darwin
import Foundation
import ReceiptKit

enum ReportFormat: String {
  case text
  case json
  case summary
}

enum ReceiptLabReporter {
  static func header(inputPath: String, variant: String? = nil) -> String {
    let color = Color.active
    let title =
      variant.map { "ReceiptLab — \(inputPath) (\($0))" }
      ?? "ReceiptLab — \(inputPath)"
    return color.dim(title) + "\n"
      + color.dim(String(repeating: "─", count: 60)) + "\n"
  }

  /// A fixture's result with its parsed totals and every check, numbered `index` of `total`.
  static func fixture(_ fixture: FixtureRunResult, index: Int, total: Int) -> String {
    let color = Color.active
    let progress = color.dim("[\(index)/\(total)]") + " "
    return progress + renderFixtureText(fixture, color: color) + "\n"
  }

  /// A fixture's result on one line.
  static func summaryLine(_ fixture: FixtureRunResult) -> String {
    let color = Color.active
    let badge = Self.badge(for: fixture, color: color)
    return "\(badge) \(fixture.label) \(color.dim("(\(timing(of: fixture)))"))\n"
  }

  /// How long the read took, and for a replay, that it was replayed.
  private static func timing(of fixture: FixtureRunResult) -> String {
    let duration = fixture.durationSeconds.map { String(format: "%.2fs", $0) }
    guard fixture.wasCached else { return duration ?? "" }
    return duration.map { "\($0) live, replayed" } ?? "replayed"
  }

  /// How many fixtures ran, passed, and failed to parse.
  static func footer(_ report: ReceiptLabReport) -> String {
    let color = Color.active
    var out = color.dim(String(repeating: "─", count: 60)) + "\n"
    out += "Fixtures: \(report.fixtures.count)\n"
    let evaluated = report.fixtures.compactMap { $0.evaluation }
    if !evaluated.isEmpty {
      let passed = evaluated.filter(\.passed).count
      let summary = "Evaluations: \(passed)/\(evaluated.count) passed"
      out += (passed == evaluated.count ? color.green(summary) : color.red(summary)) + "\n"
    }
    let errored = report.fixtures.filter { $0.parseError != nil }.count
    if errored > 0 {
      out += color.yellow("Errors: \(errored)") + "\n"
    }
    return out
  }

  /// The fixture's outcome, or RAN when it has no expected result to compare against.
  private static func badge(
    for fixture: FixtureRunResult,
    color: Color,
    bracketed: Bool = false
  ) -> String {
    func paint(_ label: String, _ style: (String) -> String) -> String {
      style(bracketed ? "[\(label)]" : label)
    }
    if let evaluation = fixture.evaluation {
      return evaluation.passed ? paint("PASS", color.green) : paint("FAIL", color.red)
    }
    return fixture.parseError == nil ? paint("RAN ", color.cyan) : paint("ERR ", color.yellow)
  }

  private static func renderFixtureText(_ fixture: FixtureRunResult, color: Color) -> String {
    var out = ""
    let badge = Self.badge(for: fixture, color: color, bracketed: true)
    let pageWord = fixture.pages == 1 ? "page" : "pages"
    let details = color.dim("(\(timing(of: fixture)), \(fixture.pages) \(pageWord))")
    out += "\(badge) \(color.bold(fixture.label))  \(details)\n"

    if let error = fixture.parseError {
      out += "       \(color.red("error:")) \(error)\n"
      return out
    }

    if let receipt = fixture.receipt {
      out += "       merchant: \(receipt.merchantName.isEmpty ? "—" : receipt.merchantName)\n"
      out += "       totals:   \(formatTotals(receipt))\n"
      if case let warnings = ReceiptWarnings.warnings(for: receipt), !warnings.isEmpty {
        out += "       warnings: \(warnings.joined(separator: ", "))\n"
      }
    }
    if let evaluation = fixture.evaluation {
      for check in evaluation.checks {
        out += renderCheckText(check, color: color)
      }
    }
    return out
  }

  private static func renderCheckText(_ check: FixtureEvaluation.Check, color: Color) -> String {
    let tag: String
    switch check.status {
    case .pass: tag = color.green("[PASS]")
    case .fail: tag = color.red("[FAIL]")
    case .skipped: tag = color.dim("[SKIP]")
    }
    let expected = check.expected ?? "—"
    let actual = check.actual ?? "—"
    let detail = check.detail.map { " \(color.dim("(\($0))"))" } ?? ""

    switch check.status {
    case .pass:
      return "       \(tag) \(check.field): \(actual)\n"
    case .skipped:
      return
        "       \(tag) \(color.dim("\(check.field): expected \(expected), actual \(actual)"))\n"
    case .fail:
      return "       \(tag) \(check.field): expected \(expected), actual \(actual)\(detail)\n"
    }
  }

  private static func formatTotals(_ receipt: ParsedReceipt) -> String {
    String(
      format: "currency=%@ subtotal=%.2f tax=%.2f tip=%.2f total=%.2f",
      receipt.currency, Double(receipt.subtotal), Double(receipt.tax), Double(receipt.tip),
      Double(receipt.total))
  }

  static func json(_ report: ReceiptLabReport) -> String {
    let payload = JSONReport(
      inputPath: report.inputPath,
      fixtureCount: report.fixtures.count,
      fixtures: report.fixtures.map(JSONFixture.init))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(payload),
      let text = String(data: data, encoding: .utf8)
    else {
      return "{}"
    }
    return text
  }

  private struct JSONReport: Encodable {
    let inputPath: String
    let fixtureCount: Int
    let fixtures: [JSONFixture]
  }

  private struct JSONFixture: Encodable {
    let label: String
    let source: String
    let pages: Int
    let durationSeconds: Double?
    let merchantName: String
    let totals: JSONTotals?
    let items: [JSONItem]
    let warnings: [String]
    let parseError: String?
    let evaluation: FixtureEvaluation?
    let cached: Bool

    init(_ fixture: FixtureRunResult) {
      label = fixture.label
      source = fixture.sourceURL.path
      pages = fixture.pages
      durationSeconds = fixture.durationSeconds
      merchantName = fixture.receipt?.merchantName ?? ""
      totals = fixture.receipt.map(JSONTotals.init)
      items = fixture.receipt?.items.map(JSONItem.init) ?? []
      warnings = fixture.receipt.map(ReceiptWarnings.warnings) ?? []
      parseError = fixture.parseError
      evaluation = fixture.evaluation
      cached = fixture.wasCached
    }
  }

  private struct JSONTotals: Encodable {
    let currency: String
    let subtotal: Double
    let tax: Double
    let tip: Double
    let total: Double
    init(_ receipt: ParsedReceipt) {
      currency = receipt.currency
      subtotal = Double(receipt.subtotal)
      tax = Double(receipt.tax)
      tip = Double(receipt.tip)
      total = Double(receipt.total)
    }
  }

  private struct JSONItem: Encodable {
    let description: String
    let quantity: Double
    let lineTotal: Double
    init(_ item: ReceiptItem) {
      description = item.description
      quantity = item.quantity
      lineTotal = Double(item.lineTotal)
    }
  }
}

private struct Color {
  let enabled: Bool

  static let active: Color = {
    let noColor = ProcessInfo.processInfo.environment["NO_COLOR"] != nil
    let isTTY = isatty(fileno(stdout)) != 0
    return Color(enabled: isTTY && !noColor)
  }()

  func wrap(_ text: String, _ code: String) -> String {
    enabled ? "\u{001B}[\(code)m\(text)\u{001B}[0m" : text
  }

  func green(_ text: String) -> String { wrap(text, "32") }
  func red(_ text: String) -> String { wrap(text, "31") }
  func yellow(_ text: String) -> String { wrap(text, "33") }
  func cyan(_ text: String) -> String { wrap(text, "36") }
  func dim(_ text: String) -> String { wrap(text, "2") }
  func bold(_ text: String) -> String { wrap(text, "1") }
}
