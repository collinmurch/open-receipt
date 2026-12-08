/// A receipt as it is being read, built from a partially generated model response.
public nonisolated struct ReceiptParsePreview: Sendable, Equatable {
  public struct Item: Sendable, Equatable {
    public var description: String
    public var quantity: Double?
    public var lineTotal: Money?
  }

  public var merchantName: String?
  public var date: String?
  public var total: Money?
  public var currency: String?
  public var items: [Item] = []

  /// The sum of the line totals read so far.
  public var itemTotal: Money {
    items.reduce(.zero) { $0 + ($1.lineTotal ?? .zero) }
  }
}
