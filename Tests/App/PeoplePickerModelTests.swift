import Testing

@testable import open_receipt

@MainActor
struct PeoplePickerModelTests {
  @Test func loadRequestsAccessWhenStatusIsNotDetermined() async {
    let model = PeoplePickerModel(
      client: .stub(
        status: .notDetermined,
        requestedStatus: .limited,
        contacts: [ContactSummary(identifier: "1", displayName: "Avery")]))

    await model.load()

    #expect(model.authorization == .limited)
    #expect(model.contacts.map(\.displayName) == ["Avery"])
  }

  @Test func loadFetchesAuthorizedContacts() async {
    let model = PeoplePickerModel(
      client: .stub(
        status: .authorized,
        contacts: [ContactSummary(identifier: "1", displayName: "Morgan")]))

    await model.load()

    #expect(model.authorization == .authorized)
    #expect(model.contacts.map(\.displayName) == ["Morgan"])
  }

  @Test func loadDoesNotFetchWhenAccessIsDenied() async {
    let model = PeoplePickerModel(client: .stub(status: .denied))

    await model.load()

    #expect(model.authorization == .denied)
    #expect(model.contacts.isEmpty)
    #expect(model.errorDescription == nil)
  }

  @Test func loadDoesNotFetchWhenAccessIsRestricted() async {
    let model = PeoplePickerModel(client: .stub(status: .restricted))

    await model.load()

    #expect(model.authorization == .restricted)
    #expect(model.contacts.isEmpty)
    #expect(model.errorDescription == nil)
  }

  @Test func searchIsCaseInsensitive() async {
    let model = PeoplePickerModel(
      client: .stub(
        status: .authorized,
        contacts: [
          ContactSummary(identifier: "1", displayName: "Alex Morgan"),
          ContactSummary(identifier: "2", displayName: "Sam Lee"),
        ]))
    await model.load()

    model.searchText = "mORg"

    #expect(model.filteredContacts.map(\.displayName) == ["Alex Morgan"])
  }

  @Test func resolvedContactsMergeWithoutDuplicates() async {
    let contact = ContactSummary(identifier: "1", displayName: "Alex Morgan")
    let model = PeoplePickerModel(
      client: .stub(status: .limited, contacts: [contact]))
    await model.load()

    _ = await model.resolveContacts(identifiers: ["1"])

    #expect(model.contacts == [contact])
  }

  @Test func requestFailureIsPresented() async {
    var client = ContactClient.stub(status: .notDetermined)
    client.requestAccess = { throw TestError.failed }
    let model = PeoplePickerModel(client: client)

    await model.load()

    #expect(model.errorDescription != nil)
  }

  @Test func reloadReplacesCachedContacts() async {
    let responses = ContactResponseSequence([
      [ContactSummary(identifier: "1", displayName: "Alex")],
      [ContactSummary(identifier: "2", displayName: "Morgan")],
    ])
    var client = ContactClient.stub()
    client.fetchContacts = { _ in await responses.next() }
    let model = PeoplePickerModel(client: client)
    await model.load()

    await model.reload()

    #expect(model.contacts.map(\.displayName) == ["Morgan"])
  }
}

private actor ContactResponseSequence {
  private var responses: [[ContactSummary]]

  init(_ responses: [[ContactSummary]]) {
    self.responses = responses
  }

  func next() -> [ContactSummary] {
    responses.removeFirst()
  }
}
