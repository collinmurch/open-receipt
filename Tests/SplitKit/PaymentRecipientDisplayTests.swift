import Testing

@testable import SplitKit

struct PaymentRecipientDisplayTests {
  @Test func venmoPhoneNumberDropsUSCountryCode() {
    let recipient = Person.Venmo.Recipient(kind: .phoneNumber, value: "1 (646) 863-9557")

    #expect(recipient.displayValue == "(646) 863-9557")
    #expect(recipient.normalizedUSPhoneNumber == "6468639557")
  }

  @Test func venmoPhoneNumberDropsPlusCountryCode() {
    let recipient = Person.Venmo.Recipient(kind: .phoneNumber, value: "+1 646-863-9557")

    #expect(recipient.displayValue == "(646) 863-9557")
  }

  @Test func venmoNonUSPhoneNumberIsUnchanged() {
    let recipient = Person.Venmo.Recipient(kind: .phoneNumber, value: "+44 20 7946 0958")

    #expect(recipient.displayValue == "+44 20 7946 0958")
    #expect(recipient.normalizedUSPhoneNumber == nil)
  }

  @Test func venmoEmailHasNoPhoneNumber() {
    let recipient = Person.Venmo.Recipient(kind: .emailAddress, value: "6468639557@example.com")

    #expect(recipient.displayValue == "6468639557@example.com")
    #expect(recipient.normalizedUSPhoneNumber == nil)
  }

  @Test func iMessagePhoneNumberIsFormatted() {
    let recipient = Person.IMessage.Recipient(kind: .phoneNumber, value: "+1 646.863.9557")

    #expect(recipient.displayValue == "(646) 863-9557")
  }

  @Test func iMessageCustomPhoneNumberIsFormatted() {
    let recipient = Person.IMessage.Recipient(kind: .custom, value: "6468639557")

    #expect(recipient.displayValue == "(646) 863-9557")
  }

  @Test func iMessageCustomEmailIsUnchanged() {
    let recipient = Person.IMessage.Recipient(kind: .custom, value: "sam6468639557@example.com")

    #expect(recipient.displayValue == "sam6468639557@example.com")
  }
}
