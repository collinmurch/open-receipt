import SplitKit

nonisolated extension ReceiptCurrency {
  /// The SF Symbol for `code`'s currency sign, or a banknote when there is none.
  static func symbolName(_ code: String) -> String {
    symbolNamesByCode[code.uppercased()] ?? "banknote"
  }

  private static let symbolNamesByCode: [String: String] = [
    "ARS": "dollarsign", "AUD": "australiandollarsign", "AWG": "florinsign",
    "AZN": "manatsign", "BRL": "brazilianrealsign", "CAD": "dollarsign", "CHF": "francsign",
    "CLP": "dollarsign", "CNY": "chineseyuanrenminbisign", "COP": "dollarsign",
    "CRC": "coloncurrencysign", "DKK": "danishkronesign", "EUR": "eurosign",
    "GBP": "sterlingsign", "GEL": "larisign", "GHS": "cedisign", "HKD": "dollarsign",
    "ILS": "shekelsign", "INR": "indianrupeesign", "JPY": "yensign", "KRW": "wonsign",
    "KZT": "tengesign", "LAK": "kipsign", "LKR": "rupeesign", "MNT": "tugriksign",
    "MXN": "dollarsign", "MYR": "malaysianringgitsign", "NGN": "nairasign",
    "NOK": "norwegiankronesign", "NPR": "rupeesign", "NZD": "dollarsign",
    "PEN": "peruviansolessign", "PHP": "pesosign", "PKR": "rupeesign", "PLN": "polishzlotysign",
    "PYG": "guaranisign", "RUB": "rublesign", "SEK": "swedishkronasign",
    "SGD": "singaporedollarsign", "THB": "bahtsign", "TRY": "turkishlirasign",
    "TWD": "dollarsign", "UAH": "hryvniasign", "USD": "dollarsign", "UYU": "dollarsign",
    "VND": "dongsign",
  ]
}
