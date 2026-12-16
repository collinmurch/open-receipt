import Foundation
import ReceiptKit
import Synchronization

public nonisolated enum ReceiptCurrency {
  /// `code` when it is a currency code, or `fallback` otherwise.
  public static func displayCode(_ code: String?, fallback: String) -> String {
    guard let code, CurrencyCode.isWellFormed(code) else { return fallback }
    return code
  }

  /// An entered code without surrounding whitespace, in capitals.
  public static func normalized(_ code: String) -> String {
    code.trimmed.uppercased()
  }

  /// The localized name of `code`, such as "US Dollar" for USD.
  public static func localizedName(_ code: String) -> String {
    Locale.current.localizedString(forCurrencyCode: code) ?? code
  }

  /// The signs written for `code`, both in the current locale and where the currency is used,
  /// such as "$" and "US$" for USD or "PLN" and "zł" for PLN.
  public static func symbols(_ code: String) -> [String] {
    var symbols = [symbol(code)]
    if let locale = nativeLocalesByCode[code] {
      let formatter = NumberFormatter()
      formatter.numberStyle = .currency
      formatter.locale = locale
      formatter.currencyCode = code
      if let native = formatter.currencySymbol, !symbols.contains(native) {
        symbols.append(native)
      }
    }
    return symbols
  }

  /// The sign written for `code` in the current locale, such as "$" for USD.
  public static func symbol(_ code: String) -> String {
    formatDetails(code).symbol
  }

  /// How many digits `code` shows after the decimal point, such as 2 for USD or 0 for JPY.
  static func fractionDigits(_ code: String) -> Int {
    formatDetails(code).fractionDigits
  }

  /// `amount` counted in `code`'s smallest unit, such as cents for USD or yen for JPY, or zero
  /// when it's too large to count. Halves round away from zero, so 1.005 USD is 101 cents.
  public static func minorUnits(_ amount: Money, code: String) -> Int {
    amount.units(places: fractionDigits(code)) ?? 0
  }

  /// The amount that `units` of `code`'s smallest unit make, such as 1.25 for 125 USD cents.
  public static func amount(minorUnits units: Int, code: String) -> Money {
    Money(units: units, places: fractionDigits(code))
  }

  /// `amount` rounded to `code`'s smallest unit, such as the nearest cent for USD.
  public static func rounded(_ amount: Money, code: String) -> Money {
    amount.rounded(places: fractionDigits(code))
  }

  private struct FormatDetails {
    let fractionDigits: Int
    let symbol: String
  }

  private static let formatDetailsByCode = Mutex<[String: FormatDetails]>([:])

  /// Number formatters are expensive to create, so each currency's details are read once.
  private static func formatDetails(_ code: String) -> FormatDetails {
    if let cached = formatDetailsByCode.withLock({ $0[code] }) { return cached }
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = code
    let details = FormatDetails(
      fractionDigits: formatter.maximumFractionDigits, symbol: formatter.currencySymbol)
    formatDetailsByCode.withLock { $0[code] = details }
    return details
  }

  private static let nativeLocalesByCode: [String: Locale] = {
    let regional = Locale.availableIdentifiers.sorted().map(Locale.init(identifier:))
      .filter { $0.region != nil }
    // Prefer each region's primary language, so PLN reads from pl_PL rather than en_PL.
    let primary = regional.filter(isPrimaryLanguageLocale)
    var locales: [String: Locale] = [:]
    for locale in primary + regional {
      guard let code = locale.currency?.identifier, locales[code] == nil else { continue }
      locales[code] = locale
    }
    return locales
  }()

  private static func isPrimaryLanguageLocale(_ locale: Locale) -> Bool {
    guard let region = locale.region, let language = locale.language.languageCode else {
      return false
    }
    let likely = Locale.Language(identifier: "und-\(region.identifier)").maximalIdentifier
    return Locale.Language(identifier: likely).languageCode == language
  }
}
