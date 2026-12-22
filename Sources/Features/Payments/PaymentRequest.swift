import Foundation
import ReceiptKit
import SplitKit

/// A payment request ready to open, or a payment to whoever paid the receipt.
nonisolated struct PaymentRequest {
  /// Which way the money goes.
  enum Direction: Equatable {
    /// To the person using the app, from whoever's share it is.
    case request
    /// From the person using the app, to `payee`, who paid the receipt.
    case payment(payee: String)
  }

  enum Action {
    case openURL(URL)
    case compose(recipient: String, body: String)
  }

  let direction: Direction
  let method: PaymentMethod
  let amount: Money
  let currency: String
  let action: Action

  /// The request's action and amount. The share's payment caption already names the method.
  var title: String {
    let amount = amount.formatted(.currency(code: currency))
    switch direction {
    case .request:
      return method == .cashApp ? "Open \(amount)" : "Request \(amount)"
    case .payment(let payee):
      let name = ParticipantShortNames.firstName(of: payee)
      // A message only says what's owed, so it doesn't promise to pay.
      return method == .iMessage ? "Message \(name)" : "Pay \(name) \(amount)"
    }
  }

  var systemImage: String {
    method == .iMessage ? "message.fill" : "arrow.up.right"
  }

  /// The note attached to requests for a receipt from `merchantName`.
  static func note(merchantName: String) -> String {
    let merchant = merchantName.trimmed
    return merchant.isEmpty ? "Open Receipt split" : "Open Receipt split for: \(merchant)"
  }

  /// A Venmo charge or payment of `amount` to `recipient`, or `nil` when the recipient can't
  /// receive one.
  static func venmoURL(
    _ direction: Direction = .request, recipient: Person.Venmo.Recipient, amount: Money,
    note: String
  ) -> URL? {
    let value: String? =
      switch recipient.kind {
      case .phoneNumber: recipient.normalizedUSPhoneNumber
      case .emailAddress: recipient.value.trimmed
      case .username: Person.Venmo.normalizedUsername(recipient.value)
      }
    guard let value, !value.isEmpty else { return nil }

    var components = URLComponents()
    components.scheme = "venmo"
    components.host = "paycharge"
    components.queryItems = [
      URLQueryItem(name: "txn", value: direction == .request ? "charge" : "pay"),
      URLQueryItem(name: "recipients", value: value),
      URLQueryItem(name: "amount", value: linkAmount(amount)),
      URLQueryItem(name: "note", value: note),
    ]
    // Venmo reads a "+" in the query as a space.
    components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
    return components.url
  }

  /// A Cash App payment of `amount` to `cashtag`, or `nil` when the cashtag can't make a link.
  static func cashAppURL(cashtag: String, amount: Money) -> URL? {
    let cashtag = Person.CashApp.normalizedCashtag(cashtag)
    let allowedCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    guard !cashtag.isEmpty, cashtag.unicodeScalars.allSatisfy(allowedCharacters.contains)
    else { return nil }

    var components = URLComponents()
    components.scheme = "https"
    components.host = "cash.app"
    components.path = "/$\(cashtag)/\(linkAmount(amount))"
    return components.url
  }

  /// A message asking for `amount`, or saying it's owed, followed by `note`, or `nil` when
  /// `currency` isn't a currency code.
  static func messageBody(
    _ direction: Direction = .request,
    amount: Money,
    currency: String,
    note: String,
    locale: Locale = .autoupdatingCurrent
  ) -> String? {
    guard CurrencyCode.isWellFormed(currency) else { return nil }
    let amount = amount.formatted(.currency(code: currency).locale(locale))
    let request =
      direction == .request
      ? "Could you pay me \(amount) when you get a chance?" : "I owe you \(amount)."
    let note = note.trimmed
    return note.isEmpty ? request : "\(request) \(note)"
  }

  /// `amount` with two decimal places and a period, as payment links expect in every locale.
  private static func linkAmount(_ amount: Money) -> String {
    amount.decimal.formatted(
      .number.precision(.fractionLength(2)).grouping(.never).locale(
        Locale(identifier: "en_US_POSIX")))
  }
}

/// What can be done about one person's share of a receipt: requesting it from them, or, when
/// someone else paid, paying the owner's own share back.
nonisolated enum PaymentRequestState {
  case ready(PaymentRequest)
  /// The share can be requested or paid once whoever that's with has a payment method.
  case needsPaymentMethod
  /// The share can't be requested or paid, with why when there's something to say.
  case unavailable(String?)

  /// The request or payment for `share` through `destination`, noting `note`.
  init(
    _ direction: PaymentRequest.Direction = .request,
    share: ReceiptParticipantShare,
    destination: PaymentDestination?,
    currency: String,
    note: String
  ) {
    let amount = share.total
    guard amount > 0 else {
      let owed = (-amount).formatted(.currency(code: currency))
      let reason =
        switch direction {
        case .request:
          amount < 0
            ? "You owe \(share.participant.displayName) \(owed)."
            : "Nothing to request from \(share.participant.displayName)."
        case .payment(let payee):
          amount < 0 ? "\(payee) owes you \(owed)." : "Nothing to pay \(payee)."
        }
      self = .unavailable(reason)
      return
    }
    guard let destination else {
      self = .needsPaymentMethod
      return
    }
    if let reason = destination.method.unsupportedCurrencyReason(currency) {
      self = .unavailable(reason)
      return
    }
    let action: PaymentRequest.Action? =
      switch destination {
      case .venmo(let recipient):
        PaymentRequest.venmoURL(direction, recipient: recipient, amount: amount, note: note)
          .map(PaymentRequest.Action.openURL)
      case .cashApp(let cashApp):
        PaymentRequest.cashAppURL(cashtag: cashApp.cashtag, amount: amount)
          .map(PaymentRequest.Action.openURL)
      case .iMessage(let recipient):
        PaymentRequest.messageBody(direction, amount: amount, currency: currency, note: note).map {
          .compose(recipient: recipient.value, body: $0)
        }
      }
    guard let action else {
      self = .unavailable(nil)
      return
    }
    self = .ready(
      PaymentRequest(
        direction: direction, method: destination.method, amount: amount, currency: currency,
        action: action)
    )
  }
}
