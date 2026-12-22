import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

struct PaymentRequestTests {
  @Test func venmoRequestOpensChargeURL() throws {
    let request = try #require(self.request())

    guard case .openURL(let url) = request.action else {
      Issue.record("Expected a URL")
      return
    }
    #expect(url.scheme == "venmo")
  }

  @Test func cashAppRequestOpensPaymentURL() throws {
    let request = try #require(self.request(destination: .cashApp(.init(cashtag: "sam"))))

    guard case .openURL = request.action else {
      Issue.record("Expected a URL")
      return
    }
    #expect(request.method == .cashApp)
  }

  @Test func iMessageRequestComposesToRecipient() throws {
    let request = try #require(
      self.request(destination: .iMessage(.init(kind: .phoneNumber, value: "6468639557"))))

    guard case .compose(let recipient, let body) = request.action else {
      Issue.record("Expected a message")
      return
    }
    #expect(recipient == "6468639557")
    #expect(body.contains("$12.50"))
  }

  @Test func venmoRequiresUSD() {
    #expect(reason(currency: "EUR") == "Venmo requires a USD receipt.")
  }

  @Test func cashAppRequiresUSD() {
    #expect(request(destination: .cashApp(.init(cashtag: "sam")), currency: "EUR") == nil)
  }

  @Test func iMessageAllowsOtherCurrencies() throws {
    let request = try #require(
      self.request(
        destination: .iMessage(.init(kind: .phoneNumber, value: "6468639557")), currency: "EUR"))

    #expect(request.currency == "EUR")
  }

  @Test func missingDestinationNeedsPaymentMethod() {
    guard case .needsPaymentMethod = state(destination: nil) else {
      Issue.record("Expected a payment method to be needed")
      return
    }
  }

  @Test func invalidRecipientIsUnavailableWithoutReason() {
    guard case .unavailable(nil) = state(destination: .venmo(.init(kind: .phoneNumber, value: "1")))
    else {
      Issue.record("Expected no request")
      return
    }
  }

  @Test func zeroShareHasNothingToRequest() {
    #expect(reason(amount: 0) == "Nothing to request from Sam.")
  }

  @Test func zeroShareWithoutDestinationHasNothingToRequest() {
    #expect(reason(destination: nil, amount: 0) == "Nothing to request from Sam.")
  }

  @Test func negativeShareSaysOwnerOwesThem() {
    #expect(reason(amount: -2.5) == "You owe Sam $2.50.")
  }

  @Test func paymentTitleNamesWhoIsPaid() throws {
    #expect(try #require(request(.payment(payee: "Sam Lee"))).title == "Pay Sam $12.50")
  }

  @Test func cashAppPaymentTitleNamesWhoIsPaid() throws {
    let request = try #require(
      self.request(.payment(payee: "Sam"), destination: .cashApp(.init(cashtag: "sam"))))

    #expect(request.title == "Pay Sam $12.50")
  }

  @Test func venmoPaymentPaysRatherThanCharges() throws {
    let request = try #require(self.request(.payment(payee: "Sam")))
    guard case .openURL(let url) = request.action else {
      Issue.record("Expected a URL")
      return
    }
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("txn", in: components) == "pay")
    #expect(queryValue("recipients", in: components) == "sam")
    #expect(queryValue("amount", in: components) == "12.50")
  }

  @Test func iMessagePaymentSaysWhatIsOwedWithoutPromisingToPay() throws {
    let request = try #require(
      self.request(
        .payment(payee: "Sam"),
        destination: .iMessage(.init(kind: .phoneNumber, value: "6468639557"))))
    guard case .compose(_, let body) = request.action else {
      Issue.record("Expected a message")
      return
    }

    #expect(request.title == "Message Sam")
    #expect(body == "I owe you $12.50. Open Receipt split for: Cafe")
  }

  @Test func venmoPaymentRequiresUSD() {
    #expect(reason(.payment(payee: "Sam"), currency: "EUR") == "Venmo requires a USD receipt.")
  }

  @Test func zeroShareHasNothingToPay() {
    #expect(reason(.payment(payee: "Sam"), amount: 0) == "Nothing to pay Sam.")
  }

  @Test func negativeShareSaysPayerOwesOwner() {
    #expect(reason(.payment(payee: "Sam"), amount: -2.5) == "Sam owes you $2.50.")
  }

  @Test func venmoTitleNamesAmount() throws {
    #expect(try #require(request()).title == "Request $12.50")
  }

  @Test func cashAppTitleOpensCashApp() throws {
    let request = try #require(self.request(destination: .cashApp(.init(cashtag: "sam"))))

    #expect(request.title == "Open $12.50")
  }

  @Test func noteNamesMerchant() {
    #expect(PaymentRequest.note(merchantName: " Cafe ") == "Open Receipt split for: Cafe")
  }

  @Test func noteWithoutMerchant() {
    #expect(PaymentRequest.note(merchantName: "  ") == "Open Receipt split")
  }

  @Test func venmoBuildsChargeRequest() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, "sam"), amount: 12.34, note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(components.scheme == "venmo")
    #expect(components.host == "paycharge")
    #expect(queryValue("txn", in: components) == "charge")
  }

  @Test func venmoIncludesRecipient() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, "sam"), amount: 12.34, note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("recipients", in: components) == "sam")
  }

  @Test func venmoNormalizesRecipient() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, "  @sam  "), amount: 12.34, note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("recipients", in: components) == "sam")
  }

  @Test func venmoIncludesPhoneNumberRecipient() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.phoneNumber, "+1 646-863-9557"),
        amount: 12.34,
        note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("recipients", in: components) == "6468639557")
  }

  @Test func venmoNormalizesTenDigitPhoneNumberRecipient() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.phoneNumber, "(646) 863-9557"),
        amount: 12.34,
        note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("recipients", in: components) == "6468639557")
  }

  @Test func venmoRejectsPhoneNumberWithoutTenUSDigits() {
    #expect(
      PaymentRequest.venmoURL(
        recipient: recipient(.phoneNumber, "+44 20 7946 0958"),
        amount: 12.34,
        note: "Receipt split") == nil)
  }

  @Test func venmoIncludesEmailAddressRecipient() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.emailAddress, "sam@example.com"),
        amount: 12.34,
        note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("recipients", in: components) == "sam@example.com")
  }

  @Test func venmoFormatsAmountWithTwoDecimalPlaces() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, "sam"), amount: 12.3, note: "Receipt split"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("amount", in: components) == "12.30")
  }

  @Test func venmoEncodesNote() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, "sam"), amount: 12.34, note: "Cafe & Bakery"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(queryValue("note", in: components) == "Cafe & Bakery")
  }

  @Test func venmoPercentEncodesPlusInNote() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, "sam"),
        amount: 12.34,
        note: "Open Receipt split for: A+B Pizza"))

    #expect(url.absoluteString.contains("A%2BB"))
  }

  @Test func venmoPercentEncodesPlusInEmailRecipient() throws {
    let url = try #require(
      PaymentRequest.venmoURL(
        recipient: recipient(.emailAddress, "sam+food@example.com"),
        amount: 12.34,
        note: "Receipt split"))

    #expect(url.absoluteString.contains("sam%2Bfood@example.com"))
  }

  @Test func venmoRejectsEmptyRecipient() {
    #expect(
      PaymentRequest.venmoURL(
        recipient: recipient(.username, " @ "), amount: 12.34, note: "Receipt split") == nil)
  }

  @Test func cashAppBuildsPaymentLink() throws {
    let url = try #require(PaymentRequest.cashAppURL(cashtag: "SomeCashtag", amount: 12.5))

    #expect(url.absoluteString == "https://cash.app/$SomeCashtag/12.50")
  }

  @Test func cashAppNormalizesLeadingDollarSign() throws {
    let url = try #require(PaymentRequest.cashAppURL(cashtag: " $$sam-123 ", amount: 2))

    #expect(url.absoluteString == "https://cash.app/$sam-123/2.00")
  }

  @Test func cashAppRejectsEmptyCashtag() {
    #expect(PaymentRequest.cashAppURL(cashtag: " $ ", amount: 12.5) == nil)
  }

  @Test func cashAppRejectsUnsafeCashtagPath() {
    #expect(PaymentRequest.cashAppURL(cashtag: "sam/other", amount: 12.5) == nil)
  }

  @Test func messageAsksForAmountWithNote() throws {
    let body = try #require(
      PaymentRequest.messageBody(
        amount: 12.5, currency: "USD", note: "Open Receipt split for: Cafe"))

    #expect(body == "Could you pay me $12.50 when you get a chance? Open Receipt split for: Cafe")
  }

  @Test func messageWithoutNote() throws {
    let body = try #require(PaymentRequest.messageBody(amount: 12.5, currency: "USD", note: "  "))

    #expect(body == "Could you pay me $12.50 when you get a chance?")
  }

  @Test func messageFormatsAmountForLocale() throws {
    let body = try #require(
      PaymentRequest.messageBody(
        amount: 1234.5, currency: "EUR", note: "", locale: Locale(identifier: "de_DE")))

    #expect(body == "Could you pay me 1.234,50\u{00A0}€ when you get a chance?")
  }

  @Test func messageRejectsInvalidCurrency() {
    #expect(PaymentRequest.messageBody(amount: 12.5, currency: "US", note: "Receipt split") == nil)
  }

  private func state(
    _ direction: PaymentRequest.Direction = .request,
    destination: PaymentDestination? = .venmo(.init(kind: .username, value: "sam")),
    currency: String = "USD",
    amount: Money = 12.5
  ) -> PaymentRequestState {
    PaymentRequestState(
      direction,
      share: ReceiptParticipantShare(
        participant: ReceiptParticipant(id: UUID(), source: .manual, displayName: "Sam"),
        items: [],
        adjustments: [],
        units: 0,
        total: amount),
      destination: destination,
      currency: currency,
      note: "Open Receipt split for: Cafe")
  }

  private func request(
    _ direction: PaymentRequest.Direction = .request,
    destination: PaymentDestination? = .venmo(.init(kind: .username, value: "sam")),
    currency: String = "USD"
  ) -> PaymentRequest? {
    guard case .ready(let request) = state(direction, destination: destination, currency: currency)
    else {
      return nil
    }
    return request
  }

  private func reason(
    _ direction: PaymentRequest.Direction = .request,
    destination: PaymentDestination? = .venmo(.init(kind: .username, value: "sam")),
    currency: String = "USD",
    amount: Money = 12.5
  ) -> String? {
    guard
      case .unavailable(let reason) = state(
        direction, destination: destination, currency: currency, amount: amount)
    else { return nil }
    return reason
  }

  private func recipient(
    _ kind: Person.Venmo.Recipient.Kind,
    _ value: String
  ) -> Person.Venmo.Recipient {
    .init(kind: kind, value: value)
  }

  private func queryValue(_ name: String, in components: URLComponents) -> String? {
    components.queryItems?.first { $0.name == name }?.value
  }
}
