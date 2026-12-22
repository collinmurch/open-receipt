import ReceiptKit
import SplitKit
import SwiftUI

struct ReceiptRequestsView: View {
  let editor: ReceiptEditor
  let onFlush: () async -> Void
  /// Takes the person back to the receipt to assign the items no one shares yet.
  let onAssignItems: () -> Void
  /// Opens a participant's saved person, to add a payment method or take them off the receipt.
  let onOpenPerson: (ReceiptParticipant.ID) -> Void
  let onRemove: (ReceiptParticipant.ID) -> Void
  /// Changes whenever saved people may have been edited elsewhere, so they're loaded again.
  let peopleRevision: Int
  /// Whether the group breakdown opens over the whole screen rather than this page, for when the
  /// page is one pane of several. It's then passed up as a `GroupShareOverlayKey` preference.
  let sharesOverScreen: Bool
  /// Whether the receipt's breakdown is open over the page, to message or share to everyone.
  @Binding var isGroupSharePresented: Bool
  @State private var people: SavedPeopleModel
  /// The participants the saved people were last loaded for.
  @State private var loadedParticipantIDs: Set<ReceiptParticipant.ID>?
  /// Where each person's contact card says to message them.
  @State private var contactRecipients: [ReceiptParticipant.ID: Person.IMessage.Recipient] = [:]
  @State private var viewedBreakdown: ViewedBreakdown?
  /// A choice of who paid that's waiting to be confirmed.
  @State private var payerChange: PayerChange?
  @State private var requester = PaymentRequester()
  @State private var haptic = HapticEvent()
  @AppStorage(Settings.defaultPaymentMethod) private var defaultPaymentMethod
  @AppStorage(Settings.groupShareIncludesEveryBreakdown) private var includesEveryBreakdown
  @Namespace private var breakdownTransition
  @Environment(AppServices.self) private var services
  @Environment(\.openURL) private var openURL
  @Environment(\.colorScheme) private var colorScheme
  @Environment(ContactPhotos.self) private var photos: ContactPhotos?

  init(
    editor: ReceiptEditor,
    peopleStorage: PeopleFileStorage,
    isGroupSharePresented: Binding<Bool>,
    onFlush: @escaping () async -> Void,
    peopleRevision: Int,
    sharesOverScreen: Bool,
    onAssignItems: @escaping () -> Void,
    onOpenPerson: @escaping (ReceiptParticipant.ID) -> Void,
    onRemove: @escaping (ReceiptParticipant.ID) -> Void
  ) {
    self.editor = editor
    self.onFlush = onFlush
    self.peopleRevision = peopleRevision
    self.sharesOverScreen = sharesOverScreen
    self.onAssignItems = onAssignItems
    self.onOpenPerson = onOpenPerson
    self.onRemove = onRemove
    _isGroupSharePresented = isGroupSharePresented
    _people = State(initialValue: SavedPeopleModel(storage: peopleStorage))
  }

  var body: some View {
    let calculation = editor.splitCalculation
    let ownShare = calculation.participantShares.first { $0.participant.source.isCurrentUser }
    let requestShares = calculation.participantShares.filter {
      !$0.participant.source.isCurrentUser
    }

    ScrollView {
      VStack(spacing: 24) {
        if let ownShare {
          shareSection("Your Share") {
            shareCard(ownShare, calculation: calculation)
          }
        }

        if !requestShares.isEmpty {
          shareSection("Remaining Shares") {
            ForEach(requestShares) { share in
              shareCard(share, calculation: calculation)
            }
          }
        }

        if calculation.unassignedItemCount > 0 {
          assignItemsButton
        } else if !requestShares.isEmpty {
          groupShareButton
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
    }
    .overlay {
      if !sharesOverScreen { groupShare }
    }
    .preference(
      key: GroupShareOverlayKey.self,
      value: sharesOverScreen && isGroupSharePresented
        ? GroupShareOverlay(view: AnyView(groupShare)) : nil
    )
    .task(id: participantIDs) {
      await loadPeople()
    }
    .onChange(of: peopleRevision) {
      Task { await people.load() }
    }
    .task(id: participantContactIdentifiers) {
      await loadMessageRecipients()
    }
    .breakdownViewer($viewedBreakdown, in: breakdownTransition)
    .haptics(haptic)
    .paymentRequestPresentation(requester)
    .errorAlert("Couldn’t Update Contact", message: $people.errorDescription)
    .alert("Change Who Paid?", isPresented: $payerChange.isPresent, presenting: payerChange) {
      change in
      Button("Change") { setPayer(change.payerID) }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text($0.warning)
    }
  }

  private var otherPayer: ReceiptParticipant? { editor.draft.otherPayer }

  /// The menu that changes who paid, once there's someone else it could be.
  private var payerMenu: PayerMenu? {
    guard editor.draft.participants.count > 1, let payer = editor.draft.payer else { return nil }
    return PayerMenu(participants: editor.draft.participants, payer: payer) { choosePayer($0) }
  }

  private func shareSection(
    _ title: String,
    @ViewBuilder cards: () -> some View
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: 12, content: cards)
    }
  }

  private func shareCard(
    _ share: ReceiptParticipantShare,
    calculation: ReceiptSplitCalculation
  ) -> some View {
    let isCurrentUser = share.participant.source.isCurrentUser
    let isFinal = calculation.unassignedItemCount == 0
    let contact = isCurrentUser ? nil : person(for: share.participant)
    let breakdown = editor.draft.breakdown(for: share, accentScheme: colorScheme, photos: photos)
    let isPayer = share.id == editor.draft.payer?.id
    return ReceiptShareCard(
      share: share,
      caption: caption(for: share, isFinal: isFinal),
      showsPaid: isPayer,
      payerMenu: isPayer ? payerMenu : nil,
      showsTotal: isFinal,
      currency: editor.draft.displayCurrency,
      onOpenContact: contact == nil ? nil : { onOpenPerson(share.participant.id) },
      onOpenBreakdown: breakdown.map { breakdown in
        {
          viewedBreakdown = ViewedBreakdown(
            sourceID: share.id, breakdown: breakdown,
            image: ReceiptBreakdownRenderer.image(for: breakdown))
        }
      }
    ) {
      if let breakdown {
        if let otherPayer {
          // Only whoever paid can ask for the others' shares, so there's only the owner's to pay.
          if isCurrentUser { paymentAction(share, payee: otherPayer, breakdown: breakdown) }
        } else if !isCurrentUser {
          paymentAction(share, payee: nil, breakdown: breakdown)
        }
      }
    }
    .matchedTransitionSource(id: share.id, in: breakdownTransition) {
      $0.clipShape(.rect(cornerRadius: ShareCard.cornerRadius))
    }
    .contextMenu {
      if !isCurrentUser {
        Button("Remove From Receipt", systemImage: "person.badge.minus", role: .destructive) {
          onRemove(share.participant.id)
        }
      }
    }
    .screenshotHighlight("request-\(share.participant.displayName)")
  }

  /// What `share`'s card says under the name: where money to or from them goes, or whom they owe
  /// when that's someone else.
  private func caption(for share: ReceiptParticipantShare, isFinal: Bool) -> ShareCaption? {
    guard !share.participant.source.isCurrentUser else { return nil }
    guard let otherPayer, otherPayer.id != share.id else {
      return .destination(
        paymentDestination(for: share.participant),
        blankMethod: person(for: share.participant)?.paymentMethods.blankMethod)
    }
    guard isFinal else { return nil }
    guard share.total != 0 else { return .debt("Owes nothing") }
    // A share is negative when it's mostly a refund.
    return .debt("\(share.total > 0 ? "Owes" : "Owed by") \(otherPayer.displayName)")
  }

  /// The request for `share`, or the payment of it to `payee` when they paid the receipt, with
  /// when it was last opened or why it can't be below.
  private func paymentAction(
    _ share: ReceiptParticipantShare,
    payee: ReceiptParticipant?,
    breakdown: ReceiptBreakdown
  ) -> some View {
    let counterparty = payee ?? share.participant
    let state = PaymentRequestState(
      payee.map { .payment(payee: $0.displayName) } ?? .request,
      share: share, destination: paymentDestination(for: counterparty),
      currency: editor.draft.displayCurrency, note: requestNote)
    let contact: Person? =
      if case .needsPaymentMethod = state { person(for: counterparty) } else { nil }
    let caption: String? =
      switch state {
      case .ready:
        if payee == nil {
          counterparty.lastRequestedAt.map {
            "Last requested \(PaymentRequestDateFormatter.formatted($0))"
          }
        } else {
          // Opening a payment doesn't say it was sent, so neither does this.
          counterparty.lastPaidAt.map {
            "Payment last opened \(PaymentRequestDateFormatter.formatted($0))"
          }
        }
      case .needsPaymentMethod:
        if payee != nil {
          "Add a payment method to pay \(counterparty.displayName)."
        } else {
          contact == nil
            ? "Add a payment method to request from \(counterparty.displayName)." : nil
        }
      case .unavailable(let reason):
        reason
      }

    return VStack(spacing: 8) {
      if case .ready(let request) = state {
        ShareRequestButton(request: request) {
          open(request, with: counterparty, breakdown: breakdown)
        }
      } else if contact != nil {
        Button {
          onOpenPerson(counterparty.id)
        } label: {
          GlassActionLabel(title: "Add Payment Method", systemImage: "plus", isCompact: true)
        }
        .glassCapsule()
      }

      if let caption {
        Text(caption)
          .font(.caption)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
  }

  private var assignItemsButton: some View {
    Button(action: onAssignItems) {
      HStack {
        Label(
          otherPayer.map { "Assign all items before paying \($0.displayName)." }
            ?? "Assign all items before sending requests.",
          systemImage: "exclamationmark.triangle"
        )
        .foregroundStyle(.orange)
        Spacer()
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
      .padding(14)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .background(
      Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: ShareCard.cornerRadius)
    )
    .accessibilityHint("Show the first item no one is assigned to")
  }

  /// Opens the receipt's breakdown over the page, to message or share to everyone.
  private var groupShareButton: some View {
    Button {
      haptic.play(.lift)
      withAnimation(.settle) { isGroupSharePresented = true }
    } label: {
      Label("Share Group Breakdown", systemImage: "square.and.arrow.up")
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
    .buttonStyle(.glass)
    .opacity(isGroupSharePresented ? 0 : 1)
  }

  @ViewBuilder
  private var groupShare: some View {
    if isGroupSharePresented,
      let breakdowns = editor.draft.allBreakdowns(accentScheme: colorScheme, photos: photos)
    {
      let others = editor.draft.participants.filter { !$0.source.isCurrentUser }
      let recipients = others.compactMap { participant in
        messageRecipient(for: participant).map {
          GroupMessageRecipient(name: participant.displayName, recipient: $0)
        }
      }
      ReceiptGroupShareView(
        breakdowns: breakdowns,
        messageRecipients: recipients,
        unreachableNames: others.filter { messageRecipient(for: $0) == nil }.map(\.displayName),
        includesEveryBreakdown: $includesEveryBreakdown,
        onMessage: { selected in
          requester.message(selected, to: recipients.map(\.recipient), onSent: playSentHaptic)
        },
        onDismiss: endGroupShare
      )
      .transition(.identity)
    }
  }

  private func person(for participant: ReceiptParticipant) -> Person? {
    people.people.person(for: participant)
  }

  /// Where to message `participant`: the iMessage recipient chosen for them, else their contact
  /// card's.
  private func messageRecipient(for participant: ReceiptParticipant) -> Person.IMessage.Recipient? {
    person(for: participant)?.paymentMethods.iMessage?.recipient
      ?? contactRecipients[participant.id]
  }

  private func paymentDestination(for participant: ReceiptParticipant) -> PaymentDestination? {
    person(for: participant)?.paymentMethods.destination(globalDefault: defaultPaymentMethod)
  }

  private var requestNote: String {
    PaymentRequest.note(merchantName: editor.draft.merchantName)
  }

  private var participantIDs: Set<ReceiptParticipant.ID> {
    Set(editor.draft.participants.map(\.id))
  }

  /// Reloads saved people when participants change, since this page stays built while people are
  /// added elsewhere and would otherwise miss their payment methods.
  private func loadPeople() async {
    let ids = participantIDs
    guard loadedParticipantIDs != ids else { return }
    await people.load()
    await people.adoptContactPaymentDefaults(from: services.contacts)
    if people.errorDescription == nil { loadedParticipantIDs = ids }
  }

  /// The contact card behind each participant picked from Contacts.
  private var participantContactIdentifiers: [ReceiptParticipant.ID: String] {
    editor.draft.participants.reduce(into: [:]) { identifiers, participant in
      if case .contact(let identifier) = participant.source {
        identifiers[participant.id] = identifier
      }
    }
  }

  /// Looks up everyone's contact card for a phone number, or an email address when one has none,
  /// to message breakdowns to. Loading with the page keeps the message actions ready before the
  /// group breakdown opens over it.
  private func loadMessageRecipients() async {
    let contactIdentifiers = participantContactIdentifiers
    let contacts = await services.contacts.contacts(
      withIdentifiers: Array(contactIdentifiers.values))
    contactRecipients = contactIdentifiers.compactMapValues {
      contacts[$0]?.defaultRecipient(Person.IMessage.Recipient.self)
    }
  }

  private func endGroupShare() {
    withAnimation(.settle) { isGroupSharePresented = false }
  }

  /// Makes `id` the one who paid, asking first when requests or payments already went out.
  private func choosePayer(_ id: ReceiptParticipant.ID) {
    if let warning = editor.draft.payerChangeWarning(to: id) {
      payerChange = PayerChange(payerID: id, warning: warning)
    } else {
      setPayer(id)
    }
  }

  private func setPayer(_ id: ReceiptParticipant.ID) {
    haptic.play(.selection)
    withAnimation(.settle) { editor.draft.setPayer(id) }
    Task { await onFlush() }
  }

  /// Opens a request from `counterparty`, or a payment to them.
  private func open(
    _ request: PaymentRequest,
    with counterparty: ReceiptParticipant,
    breakdown: ReceiptBreakdown
  ) {
    requester.open(request, breakdown: breakdown, openURL: openURL) {
      if request.direction == .request {
        editor.draft.recordRequest(for: counterparty.id, at: Date())
      } else if request.method != .iMessage {
        // A message says what's owed without paying it.
        editor.draft.recordPayment(to: counterparty.id, at: Date())
      }
      playSentHaptic()
      Task { await onFlush() }
    }
  }

  private func playSentHaptic() {
    haptic.play(.success)
  }
}

/// Who is about to be the one who paid, and why to check first.
private struct PayerChange {
  let payerID: ReceiptParticipant.ID
  let warning: String
}

/// The group breakdown, opened from a payments page that is one pane of several, for the screen
/// holding the panes to draw over all of them.
struct GroupShareOverlay {
  let view: AnyView
}

struct GroupShareOverlayKey: PreferenceKey {
  static let defaultValue: GroupShareOverlay? = nil

  static func reduce(value: inout GroupShareOverlay?, nextValue: () -> GroupShareOverlay?) {
    value = value ?? nextValue()
  }
}
