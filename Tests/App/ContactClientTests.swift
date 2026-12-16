import Testing

@testable import SplitKit
@testable import open_receipt

struct ContactClientTests {
  @Test func contactDefaultsVenmoToFirstPhoneNumber() {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      phoneNumbers: [
        .init(label: "mobile", value: "646-555-0100"),
        .init(label: "home", value: "212-555-0100"),
      ],
      emailAddresses: [.init(label: "home", value: "avery@example.com")])

    #expect(contact.defaultRecipient(Person.Venmo.Recipient.self)?.kind == .phoneNumber)
    #expect(contact.defaultRecipient(Person.Venmo.Recipient.self)?.value == "646-555-0100")
  }

  @Test func contactDefaultsVenmoToEmailWhenPhoneIsUnavailable() {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      emailAddresses: [.init(label: "home", value: "avery@example.com")])

    #expect(contact.defaultRecipient(Person.Venmo.Recipient.self)?.kind == .emailAddress)
    #expect(contact.defaultRecipient(Person.Venmo.Recipient.self)?.value == "avery@example.com")
  }

  @Test func contactHasNoDefaultVenmoRecipientWithoutContactValues() {
    let contact = ContactSummary(identifier: "1", displayName: "Avery")

    #expect(contact.defaultRecipient(Person.Venmo.Recipient.self) == nil)
  }

  @Test func contactMergesMobileAndIPhoneLabelsForSameNumber() throws {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      phoneNumbers: [
        .init(label: "iPhone", value: "+1 (646) 555-0100"),
        .init(label: "mobile", value: "646-555-0100"),
      ])

    let phoneNumber = try #require(contact.phoneNumbers.first)
    #expect(contact.phoneNumbers.count == 1)
    #expect(phoneNumber.label?.lowercased() == "mobile")
  }

  @Test func contactPrefersMobileLabelForDuplicateNumber() throws {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      phoneNumbers: [
        .init(label: "home", value: "646-555-0100"),
        .init(label: "mobile", value: "(646) 555-0100"),
      ])

    let phoneNumber = try #require(contact.phoneNumbers.first)
    #expect(contact.phoneNumbers.count == 1)
    #expect(phoneNumber.label == "mobile")
  }

  @Test func contactKeepsDistinctMobileNumbers() {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      phoneNumbers: [
        .init(label: "mobile", value: "646-555-0100"),
        .init(label: "iPhone", value: "212-555-0100"),
      ])

    #expect(contact.phoneNumbers.count == 2)
    #expect(contact.phoneNumbers.allSatisfy { $0.label?.lowercased() == "mobile" })
  }

  @Test func adoptingRecipientsFillsMissingVenmo() {
    var methods = Person.PaymentMethods()

    let adopted = methods.adoptRecipients(of: avery)

    #expect(adopted)
    #expect(methods.venmo?.recipient == .init(kind: .phoneNumber, value: "646-555-0100"))
  }

  @Test func adoptingRecipientsKeepsExistingVenmo() {
    var methods = Person.PaymentMethods()
    methods.venmo = .init(username: "avery")

    _ = methods.adoptRecipients(of: avery)

    #expect(methods.venmo?.recipient.value == "avery")
  }

  @Test func adoptingRecipientsWithNothingMissingChangesNothing() {
    var methods = Person.PaymentMethods()
    methods.venmo = .init(username: "avery")
    methods.iMessage = .init(recipient: .init(kind: .custom, value: "avery"))

    let adopted = methods.adoptRecipients(of: avery)

    #expect(!adopted)
  }

  @Test func contactsWithoutAccessAreNone() async {
    let client = ContactClient.stub(status: .denied, contacts: [avery])

    let contacts = await client.contacts(withIdentifiers: ["contact-1"])

    #expect(contacts.isEmpty)
  }

  @Test func contactsAreByIdentifier() async {
    let client = ContactClient.stub(contacts: [avery])

    let contacts = await client.contacts(withIdentifiers: ["contact-1"])

    #expect(contacts["contact-1"] == avery)
  }

  @Test func contactDefaultsIMessageToFirstPhoneNumber() {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      phoneNumbers: [.init(label: "mobile", value: "646-555-0100")],
      emailAddresses: [.init(label: "home", value: "avery@example.com")])

    #expect(contact.defaultRecipient(Person.IMessage.Recipient.self)?.kind == .phoneNumber)
    #expect(contact.defaultRecipient(Person.IMessage.Recipient.self)?.value == "646-555-0100")
  }

  @Test func contactDefaultsIMessageToEmailWhenPhoneIsUnavailable() {
    let contact = ContactSummary(
      identifier: "1",
      displayName: "Avery",
      emailAddresses: [.init(label: "home", value: "avery@example.com")])

    #expect(contact.defaultRecipient(Person.IMessage.Recipient.self)?.kind == .emailAddress)
    #expect(contact.defaultRecipient(Person.IMessage.Recipient.self)?.value == "avery@example.com")
  }

  private let avery = ContactSummary(
    identifier: "contact-1",
    displayName: "Avery",
    phoneNumbers: [.init(label: "mobile", value: "646-555-0100")])
}
