import Testing

@testable import SplitKit
@testable import open_receipt

struct PaymentMethodsDraftTests {
  @Test func uneditedDraftAppliesSavedMethods() {
    let saved = Person.PaymentMethods(
      defaultMethod: .cashApp,
      venmo: .init(username: "sam"),
      cashApp: .init(cashtag: "sam"),
      iMessage: .init(recipient: .init(kind: .custom, value: "sam@example.com")))
    var methods = saved

    PaymentMethodsDraft(saved).apply(to: &methods)

    #expect(methods == saved)
  }

  @Test func blankFieldsRemoveMethods() {
    var methods = Person.PaymentMethods(
      venmo: .init(username: "sam"),
      cashApp: .init(cashtag: "sam"),
      iMessage: .init(recipient: .init(kind: .custom, value: "sam@example.com")))
    var draft = PaymentMethodsDraft(methods)
    draft.venmoUsername = ""
    draft.cashtag = " "
    draft.customIMessageRecipient = "\n"

    draft.apply(to: &methods)

    #expect(methods.venmo == nil)
    #expect(methods.cashApp == nil)
    #expect(methods.iMessage == nil)
  }

  @Test func contactRecipientKeepsTypedUsername() {
    var methods = Person.PaymentMethods()
    var draft = PaymentMethodsDraft(methods)
    draft.venmoRecipient = .phoneNumber("5551234567")
    draft.venmoUsername = "sam"

    draft.apply(to: &methods)

    #expect(methods.venmo == .init(recipient: .phoneNumber("5551234567"), customUsername: "sam"))
  }

  @Test func suggestPicksContactRecipients() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())

    draft.suggest(from: contact, unlessSetIn: Person.PaymentMethods())

    #expect(draft.venmoRecipient == .phoneNumber("5551234567"))
    #expect(draft.iMessageRecipient == .phoneNumber("5551234567"))
  }

  @Test func suggestKeepsWhatWasTyped() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())
    draft.venmoUsername = "sam"
    draft.customIMessageRecipient = "sam@example.com"

    draft.suggest(from: contact, unlessSetIn: Person.PaymentMethods())

    #expect(draft.venmoRecipient == nil)
    #expect(draft.iMessageRecipient == nil)
  }

  @Test func suggestSkipsSavedMethods() {
    let saved = Person.PaymentMethods(
      venmo: .init(username: "sam"),
      iMessage: .init(recipient: .init(kind: .custom, value: "sam@example.com")))
    var draft = PaymentMethodsDraft(saved)
    draft.venmoUsername = ""
    draft.customIMessageRecipient = ""

    draft.suggest(from: contact, unlessSetIn: saved)

    #expect(draft.venmoRecipient == nil)
    #expect(draft.iMessageRecipient == nil)
  }

  private var contact: ContactSummary {
    ContactSummary(
      identifier: "sam",
      displayName: "Sam",
      phoneNumbers: [.init(label: nil, value: "5551234567")])
  }

  @Test func emptyCashtagIsBlank() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())
    draft.cashtag = " $ "

    #expect(draft.isBlank(.cashApp))
  }

  @Test func typedCashtagIsNotBlank() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())
    draft.cashtag = "sam"

    #expect(!draft.isBlank(.cashApp))
  }

  @Test func emptyVenmoUsernameIsBlank() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())
    draft.venmoUsername = "@"

    #expect(draft.isBlank(.venmo))
  }

  @Test func venmoContactRecipientIsNotBlank() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())
    draft.venmoRecipient = .phoneNumber("5551234567")

    #expect(!draft.isBlank(.venmo))
  }

  @Test func emptyIMessageRecipientIsBlank() {
    var draft = PaymentMethodsDraft(Person.PaymentMethods())
    draft.customIMessageRecipient = " "

    #expect(draft.isBlank(.iMessage))
  }

  @Test func noMethodIsNeverBlank() {
    #expect(!PaymentMethodsDraft(Person.PaymentMethods()).isBlank(.none))
  }
}
