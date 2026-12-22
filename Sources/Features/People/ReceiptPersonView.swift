import SplitKit
import SwiftUI

/// A receipt participant's saved person, opened from the receipt, where they can be taken off it.
struct ReceiptPersonView: View {
  let editor: ReceiptEditor
  let participantID: ReceiptParticipant.ID
  let onRemove: (ReceiptParticipant.ID) -> Void
  @State private var people: SavedPeopleModel
  @Environment(\.dismiss) private var dismiss

  init(
    editor: ReceiptEditor,
    participantID: ReceiptParticipant.ID,
    peopleStorage: PeopleFileStorage,
    onRemove: @escaping (ReceiptParticipant.ID) -> Void
  ) {
    self.editor = editor
    self.participantID = participantID
    self.onRemove = onRemove
    _people = State(initialValue: SavedPeopleModel(storage: peopleStorage))
  }

  var body: some View {
    NavigationStack {
      content
        .toolbar {
          ToolbarItem(placement: .topBarLeading) {
            Button(role: .close) { dismiss() }
          }
        }
    }
    .task { await people.load() }
    .errorAlert("Couldn’t Update Contact", message: $people.errorDescription)
  }

  @ViewBuilder
  private var content: some View {
    if let participant {
      if let person = people.people.person(for: participant) {
        PersonDetailView(
          person: person,
          showsReceipts: false,
          onSave: { await people.save($0) },
          onDelete: { await people.delete($0) },
          receiptRemoval: removal(of: participant)
        )
      } else if people.isLoading {
        ProgressView()
      } else {
        ContentUnavailableView {
          Label(participant.displayName, systemImage: "person.crop.circle")
        } description: {
          Text("This person is no longer saved.")
        } actions: {
          Button("Remove From Receipt", role: .destructive) {
            remove(participant)
          }
        }
      }
    }
  }

  private var participant: ReceiptParticipant? {
    editor.draft.participants.first { $0.id == participantID }
  }

  private func removal(of participant: ReceiptParticipant) -> PersonDetailView.ReceiptRemoval {
    PersonDetailView.ReceiptRemoval(consequences: consequences(of: participant)) {
      remove(participant)
    }
  }

  private func remove(_ participant: ReceiptParticipant) {
    dismiss()
    onRemove(participant.id)
  }

  private func consequences(of participant: ReceiptParticipant) -> String? {
    let soleItemCount = editor.draft.items.count(where: { $0.participantIDs == [participant.id] })
    var consequences: [String] = []
    if soleItemCount > 0 {
      let items = String(inflecting: "^[\(soleItemCount) item](inflect: true)")
      consequences.append("\(items) only they had will need to be assigned again.")
    }
    if editor.draft.payerID == participant.id {
      consequences.append("They paid, so the receipt will say you did instead.")
    }
    if participant.lastRequestedAt != nil {
      consequences.append("You’ve already sent them a request.")
    }
    if participant.lastPaidAt != nil {
      consequences.append("You’ve already opened a payment to them.")
    }
    return consequences.isEmpty ? nil : consequences.joined(separator: " ")
  }
}
