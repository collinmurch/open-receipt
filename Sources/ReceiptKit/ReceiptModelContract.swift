import Foundation
import FoundationModels

public nonisolated enum ReceiptModelContract {
  public static let version = 2

  static let instructions = """
    Read one purchase receipt from the supplied images. The images may show overlapping parts of the receipt in any order. Use only visible print.
    When overlapping images show the same printed row, return it once. Rows with identical text at different places on the receipt are separate charges.
    Return each nonzero purchase charge from the item section exactly once, in printed order. The item section ends at the printed subtotal, or at the first total when no subtotal is printed.
    A product row and its following quantity, weight, unit-price, or tare lines describe one purchase. Use those detail lines to set the product quantity and line total. Do not return them as separate items.
    Items are the charges that the printed subtotal adds up. A nonzero charge printed among the items is an item unless it is a product detail, discount, or savings row. A tax, fee, or deposit row printed under a product, before the next product, is an item.
    Do not return zero-value rows or discount and savings rows as items. Combine printed discounts and savings in the savings field.
    When a subtotal is printed, compare it with the sum of item line totals and account for printed savings exactly once. If they do not reconcile, recheck the item section for omitted or duplicated rows.
    TaxComponents contains only tax lines printed in the receipt summary after the subtotal, which the subtotal does not include. Never return them as items. Transcribe each summary tax label and charged amount. Ignore percentage rates.
    """

  static let prompt =
    "Parse the supplied images as one receipt into the requested structure."

  /// Greedy, so the same pages always read the same way.
  static let options = GenerationOptions(samplingMode: .greedy)

  /// Everything the model is told besides the pages and the `ReceiptParserConfiguration`. The
  /// response schema is part of it, because the order of its properties changes what the model
  /// writes.
  public static var requestDescription: String {
    [
      "v\(version)", instructions, prompt, String(describing: options),
      description(of: Response.generationSchema),
    ]
    .joined(separator: "\n")
  }

  static func description(of schema: GenerationSchema) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(schema)).map { String(decoding: $0, as: UTF8.self) } ?? ""
  }

  public static func imageLabel(at index: Int) -> String {
    "receipt-image-\(index + 1)"
  }

  static func receipt(from response: Response) -> ParsedReceipt {
    ParsedReceipt(
      merchantName: response.merchantName.trimmed,
      date: response.date.trimmed,
      subtotal: amount(response.subtotal),
      tax: response.taxComponents.reduce(.zero) { $0 + amount($1.amount) },
      tip: amount(response.tip),
      savings: amount(response.savings).magnitude,
      total: amount(response.total),
      currency: response.currency.trimmed.uppercased(),
      payment: response.payment?.parsedPayment,
      items: response.items.filter { $0.lineTotal != 0 }.map(\.parsedItem))
  }

  /// The amount the model wrote as `value`, or zero when it isn't a finite number.
  private static func amount(_ value: Double) -> Money {
    Money(value) ?? .zero
  }

  static func preview(from partial: Response.PartiallyGenerated) -> ReceiptParsePreview {
    let currency = partial.currency?.trimmed.uppercased()
    return ReceiptParsePreview(
      merchantName: partial.merchantName.flatMap(nonEmpty),
      date: partial.date.flatMap(nonEmpty),
      total: partial.total.flatMap { Money($0) },
      currency: currency.flatMap { CurrencyCode.isWellFormed($0) ? $0 : nil },
      items: (partial.items ?? []).compactMap { item in
        guard let description = item.description.flatMap(nonEmpty) else { return nil }
        return ReceiptParsePreview.Item(
          description: description,
          quantity: item.quantity,
          lineTotal: item.lineTotal.flatMap { Money($0) })
      })
  }

  private static func nonEmpty(_ value: String) -> String? {
    let trimmed = value.trimmed
    return trimmed.isEmpty ? nil : trimmed
  }

  // The model writes these properties in declaration order. Each array must be followed by a
  // property printed below its rows: with nothing left to write, greedy decoding never closes the
  // last array and copies the rest of the receipt into it, then repeats a line until the context
  // runs out. The summary amounts stay ahead of the items: putting the items first misaligned
  // the price column of a crumpled fixture.
  @Generable(description: "A faithful structured representation of one purchase receipt")
  struct Response: Codable {
    @Guide(description: "Merchant name exactly as printed, or an empty string")
    let merchantName: String
    @Guide(description: "Purchase date as YYYY-MM-DD, or an empty string")
    let date: String
    @Guide(description: "Printed subtotal before tax, or zero when absent")
    let subtotal: Double
    @Guide(description: "Printed tip or gratuity, or zero when absent")
    let tip: Double
    @Guide(description: "Printed receipt-level savings, or zero when absent")
    let savings: Double
    @Guide(description: "Three-letter ISO 4217 currency code")
    let currency: String
    @Guide(description: "Payment details when explicitly printed")
    let payment: Payment?
    @Guide(description: "Nonzero charged rows from the item section")
    let items: [Item]
    @Guide(description: "Tax lines from the receipt summary")
    let taxComponents: [TaxComponent]
    @Guide(description: "Final printed amount paid or due")
    let total: Double
  }

  @Generable(description: "One tax line from the receipt summary")
  struct TaxComponent: Codable {
    let label: String
    @Guide(description: "Charged amount, not the percentage rate")
    let amount: Double
  }

  @Generable(description: "One nonzero charged row from the item section")
  struct Item: Codable {
    let description: String
    @Guide(description: "Printed quantity, or one when absent")
    let quantity: Double
    @Guide(description: "Printed total for this purchase row")
    let lineTotal: Double

    var parsedItem: ReceiptItem {
      ReceiptItem(
        description: description.trimmed,
        quantity: quantity,
        lineTotal: ReceiptModelContract.amount(lineTotal))
    }
  }

  @Generable(description: "Payment details explicitly printed on the receipt")
  struct Payment: Codable {
    @Guide(description: "Printed payment method, or an empty string")
    let method: String
    @Guide(description: "Printed final four card digits, or an empty string")
    let last4: String
    @Guide(description: "Printed authorization code, or an empty string")
    let authCode: String

    var parsedPayment: ReceiptPayment? {
      let method = nonEmpty(method)
      let last4 = nonEmpty(last4)
      let authCode = nonEmpty(authCode)
      guard method != nil || last4 != nil || authCode != nil else { return nil }
      return ReceiptPayment(method: method, last4: last4, authCode: authCode)
    }
  }
}
