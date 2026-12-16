import Contacts
import ContactsUI
import ReceiptKit
import SplitKit
import SwiftUI

struct ReceiptPeopleView: View {
  let editor: ReceiptEditor
  private let contactClient: ContactClient
  @State private var contactModel: PeoplePickerModel
  @State private var peopleModel: SavedPeopleModel
  @State private var isNewPersonPresented = false
  @State private var initialParticipants: [ReceiptParticipant]
  @Environment(\.dismiss) private var dismiss

  init(
    editor: ReceiptEditor,
    contactClient: ContactClient,
    peopleStorage: PeopleFileStorage
  ) {
    self.editor = editor
    self.contactClient = contactClient
    contactModel = PeoplePickerModel(client: contactClient)
    peopleModel = SavedPeopleModel(storage: peopleStorage)
    initialParticipants = editor.draft.participants
  }

  var body: some View {
    @Bindable var contactModel = contactModel

    NavigationStack {
      List {
        selectedPeopleSection

        Section {
          Button("New Person", systemImage: "person.crop.circle.badge.plus") {
            isNewPersonPresented = true
          }
        }

        let savedPeople = filteredSavedPeople
        if !savedPeople.isEmpty {
          savedPeopleSection(savedPeople)
        }

        if contactModel.isLoading || peopleModel.isLoading {
          Section {
            LoadingRow(title: "Loading people")
          }
        } else if contactModel.canReadContacts {
          contactsSection
        } else {
          ContactsUnavailableSection(
            authorization: contactModel.authorization,
            settingsMessage: "Allow Contacts access in Settings to add people from your contacts.")
        }

        if let errorDescription = contactModel.errorDescription ?? peopleModel.errorDescription {
          Section {
            Label(errorDescription, systemImage: "exclamationmark.triangle")
              .foregroundStyle(.secondary)
            Button("Retry") {
              Task { await load() }
            }
          }
        }
      }
      .readableWidth()
      .navigationTitle("People")
      .navigationBarTitleDisplayMode(.inline)
      .searchable(text: $contactModel.searchText, prompt: "Search people")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          if hasChanges {
            Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
          } else {
            Button(role: .close) { dismiss() }
          }
        }
      }
      .animation(.selectionChange, value: hasChanges)
      .sheet(isPresented: $isNewPersonPresented) {
        NewPersonView { name in
          Task {
            guard let person = await peopleModel.include(name: name) else { return }
            addToDraft(person)
          }
        }
      }
      .contactAccessPicker(isPresented: $contactModel.isContactAccessPickerPresented) {
        identifiers in
        Task { await addResolvedContacts(identifiers) }
      }
      .task { await load() }
      .task {
        for await _ in NotificationCenter.default.notifications(named: .CNContactStoreDidChange) {
          await contactModel.reload()
        }
      }
    }
  }

  private var selectedPeopleSection: some View {
    Section("On This Receipt") {
      ForEach(editor.draft.participants) { participant in
        if participant.source.isCurrentUser {
          NavigationLink {
            OwnerContactPicker(
              contactClient: contactClient,
              selectedIdentifier: participant.source.contactIdentifier,
              onSelect: selectOwner)
          } label: {
            participantLabel(participant) {
              Text("Owner")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        } else {
          participantLabel(participant) {
            // Borderless keeps the button's tap to its icon instead of the whole row.
            Button("Remove \(participant.displayName)", systemImage: "minus.circle") {
              removeParticipant(participant.id)
            }
            .buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  private func participantLabel(
    _ participant: ReceiptParticipant,
    @ViewBuilder accessory: () -> some View
  ) -> some View {
    HStack(spacing: 12) {
      ContactAvatarView(
        name: participant.displayName,
        contactIdentifier: participant.source.contactIdentifier)
      Text(participant.displayName)
      Spacer()
      accessory()
    }
  }

  private var hasChanges: Bool {
    editor.draft.participants != initialParticipants
  }

  private var ownerContactIdentifier: String? {
    editor.draft.currentUser?.source.contactIdentifier
  }

  private func selectOwner(_ contact: ContactSummary?) {
    guard let contact else {
      setDraftOwner(nil)
      return
    }
    let owner = ReceiptOwner(contact)
    setDraftOwner(owner)
    Task { await peopleModel.adoptOwner(owner) }
  }

  private func savedPeopleSection(_ people: [Person]) -> some View {
    Section("Saved People") {
      ForEach(people) { person in
        selectionRow(
          name: person.displayName,
          contactIdentifier: person.contactIdentifier,
          participant: { draft in
            draft.participant(forPersonID: person.id)
              ?? person.contactIdentifier.flatMap(draft.participant(forContactIdentifier:))
          }
        ) {
          await peopleModel.include(person)
        }
      }
    }
  }

  private var contactsSection: some View {
    // The owner is already listed among the receipt's people, so it is never offered here.
    let contacts = contactModel.filteredContacts.filter {
      $0.identifier != ownerContactIdentifier
    }
    return Section("Contacts") {
      LimitedContactAccessRows(model: contactModel) { identifiers in
        Task { await addResolvedContacts(identifiers) }
      }

      if contacts.isEmpty {
        Text("No matching contacts")
          .foregroundStyle(.secondary)
      } else {
        ForEach(contacts) { contact in
          selectionRow(
            name: contact.displayName,
            contactIdentifier: contact.identifier,
            participant: { $0.participant(forContactIdentifier: contact.identifier) }
          ) {
            await peopleModel.include(contact)
          }
        }
      }
    }
  }

  private var filteredSavedPeople: [Person] {
    let query = contactModel.searchQuery
    let people = peopleModel.people.filter { !$0.isContact(ownerContactIdentifier) }
    guard !query.isEmpty else { return people }
    return people.filter {
      $0.displayName.localizedCaseInsensitiveContains(query)
    }
  }

  /// A person who can be picked for the receipt: tapping removes the participant `participant`
  /// finds, or adds the person `include` saves when they aren't on it.
  private func selectionRow(
    name: String,
    contactIdentifier: String?,
    participant: @escaping (ReceiptDraft) -> ReceiptParticipant?,
    include: @escaping @MainActor () async -> Person?
  ) -> some View {
    ReceiptPersonSelectionButton(
      editor: editor, name: name, contactIdentifier: contactIdentifier, participant: participant
    ) { participant in
      if let participant {
        removeParticipant(participant.id)
      } else {
        Task {
          guard let person = await include() else { return }
          addToDraft(person)
        }
      }
    }
  }

  private func addToDraft(_ person: Person) {
    withAnimation(.selectionChange) {
      _ = editor.draft.addPerson(person)
    }
  }

  private func removeParticipant(_ id: ReceiptParticipant.ID) {
    withAnimation(.selectionChange) {
      editor.draft.removeParticipant(id: id)
    }
  }

  private func setDraftOwner(_ owner: ReceiptOwner?) {
    withAnimation(.selectionChange) {
      editor.draft.setOwner(owner)
    }
  }

  private func load() async {
    async let contacts: Void = contactModel.load()
    async let people: Void = peopleModel.load()
    _ = await (contacts, people)
  }

  private func addResolvedContacts(_ identifiers: [String]) async {
    let contacts = await contactModel.resolveContacts(identifiers: identifiers)
    for contact in contacts {
      guard let person = await peopleModel.include(contact) else { continue }
      addToDraft(person)
    }
  }
}

/// A row of the people picker. It looks its participant up in its own body, so it observes the
/// receipt itself: a row the list adds in the same update as the person, as New Person does,
/// otherwise keeps the selection it was built with.
private struct ReceiptPersonSelectionButton: View {
  let editor: ReceiptEditor
  let name: String
  let contactIdentifier: String?
  let participant: (ReceiptDraft) -> ReceiptParticipant?
  let action: (ReceiptParticipant?) -> Void

  var body: some View {
    let participant = participant(editor.draft)
    Button {
      action(participant)
    } label: {
      PersonSelectionRow(
        name: name, contactIdentifier: contactIdentifier, isSelected: participant != nil)
    }
    .buttonStyle(.plain)
  }
}

private struct NewPersonView: View {
  private nonisolated enum Field: Hashable {
    case name
  }

  let onAdd: (String) -> Void
  @State private var name = ""
  @FocusState private var focusedField: Field?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        TextField("Name", text: $name)
          .textContentType(.name)
          .submitLabel(.done)
          .onSubmit(addPerson)
          .focused($focusedField, equals: .name)
      }
      .keyboardNavigation($focusedField, through: [.name])
      .readableWidth()
      .navigationTitle("New Person")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .cancel) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add", systemImage: "checkmark", role: .confirm, action: addPerson)
            .disabled(trimmedName.isEmpty)
        }
      }
    }
    .presentationDetents([.medium])
  }

  private var trimmedName: String {
    name.trimmed
  }

  private func addPerson() {
    guard !trimmedName.isEmpty else { return }
    onAdd(trimmedName)
    dismiss()
  }
}
