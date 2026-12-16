import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct SavedPeopleModelTests {
  @Test func includingContactAdoptsItsPaymentDefaults() async throws {
    let model = makeModel()

    let included = await model.include(avery)

    let person = try #require(included)
    #expect(person.paymentMethods.venmo?.recipient == venmoPhone)
    #expect(person.paymentMethods.iMessage?.recipient == iMessagePhone)
  }

  @Test func adoptContactPaymentDefaultsFillsMissingMethods() async throws {
    let model = makeModel()
    try await saveLinkedPerson(in: model)

    await model.adoptContactPaymentDefaults(from: client)

    let saved = try #require(model.people.first)
    #expect(saved.paymentMethods.venmo?.recipient == venmoPhone)
    #expect(saved.paymentMethods.iMessage?.recipient == iMessagePhone)
  }

  @Test func adoptContactPaymentDefaultsKeepsExistingVenmo() async throws {
    let model = makeModel()
    try await saveLinkedPerson(in: model, venmo: .init(username: "avery"))

    await model.adoptContactPaymentDefaults(from: client)

    let saved = try #require(model.people.first)
    #expect(saved.paymentMethods.venmo?.recipient.kind == .username)
    #expect(saved.paymentMethods.venmo?.recipient.value == "avery")
    #expect(saved.paymentMethods.iMessage?.recipient == iMessagePhone)
  }

  @Test func deleteRemovesPersonFromList() async throws {
    let model = makeModel()
    let included = await model.include(name: "Sam")
    let person = try #require(included)

    let didDelete = await model.delete(person)

    #expect(didDelete)
    #expect(model.people.isEmpty)
  }

  private let phone = "646-555-0100"

  private var venmoPhone: Person.Venmo.Recipient {
    Person.Venmo.Recipient(kind: .phoneNumber, value: phone)
  }

  private var iMessagePhone: Person.IMessage.Recipient {
    Person.IMessage.Recipient(kind: .phoneNumber, value: phone)
  }

  private var avery: ContactSummary {
    ContactSummary(
      identifier: "contact-1",
      displayName: "Avery",
      phoneNumbers: [.init(label: "mobile", value: phone)])
  }

  private var client: ContactClient {
    .stub(contacts: [avery])
  }

  private func makeModel() -> SavedPeopleModel {
    SavedPeopleModel(storage: .isolated())
  }

  private func saveLinkedPerson(
    in model: SavedPeopleModel,
    venmo: Person.Venmo? = nil
  ) async throws {
    let included = await model.include(name: avery.displayName)
    var person = try #require(included)
    person.contactIdentifier = avery.identifier
    person.paymentMethods.venmo = venmo
    let saved = await model.save(person)
    #expect(saved != nil)
  }
}
