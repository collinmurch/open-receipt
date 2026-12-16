import Foundation

public nonisolated enum PaymentMethod: String, CaseIterable, Codable, Hashable, Identifiable,
  Sendable
{
  case venmo
  case cashApp
  case iMessage
  case none

  public var id: Self { self }

  public var title: String {
    switch self {
    case .venmo:
      "Venmo"
    case .cashApp:
      "Cash App"
    case .iMessage:
      "iMessage"
    case .none:
      "None"
    }
  }

  /// What to say when this method is chosen but nothing says where to send requests.
  public var blankMessage: String? {
    switch self {
    case .venmo:
      "Venmo username can’t be blank"
    case .cashApp:
      "Cashtag can’t be blank"
    case .iMessage:
      "iMessage phone or email can’t be blank"
    case .none:
      nil
    }
  }

  public var iconAssetName: String? {
    switch self {
    case .venmo:
      "PaymentMethods/venmo"
    case .cashApp:
      "PaymentMethods/cashApp"
    case .iMessage:
      "PaymentMethods/iMessage"
    case .none:
      nil
    }
  }

  /// The one currency requests through this method can be in, or `nil` when any will do. Venmo
  /// and Cash App only move USD.
  private var requiredCurrency: String? {
    switch self {
    case .venmo, .cashApp:
      "USD"
    case .iMessage, .none:
      nil
    }
  }

  /// Why requests through this method can't be in `currency`, or `nil` when they can.
  public func unsupportedCurrencyReason(_ currency: String) -> String? {
    guard let requiredCurrency, requiredCurrency != currency else { return nil }
    return "\(title) requests require a \(requiredCurrency) receipt."
  }
}

public nonisolated enum PaymentDestination: Equatable, Sendable {
  case venmo(Person.Venmo.Recipient)
  case cashApp(Person.CashApp)
  case iMessage(Person.IMessage.Recipient)

  public var method: PaymentMethod {
    switch self {
    case .venmo:
      .venmo
    case .cashApp:
      .cashApp
    case .iMessage:
      .iMessage
    }
  }

  public var displayValue: String {
    switch self {
    case .venmo(let recipient):
      recipient.displayValue
    case .cashApp(let cashApp):
      cashApp.displayValue
    case .iMessage(let recipient):
      recipient.displayValue
    }
  }
}
