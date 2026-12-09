import ReceiptKit
import SwiftUI

/// A field typed in while editing a receipt.
nonisolated enum ReceiptEditField: Hashable {
  case merchant
  case amount(ReceiptAmountField)
}

struct ReceiptReviewView: View {
  /// How far the bottom bar slides to leave the screen while editing. It only slides: fading glass
  /// renders it against the page background, which covers the rows behind it.
  private static let bottomBarExitDistance: CGFloat = 300
  /// How long the receipt shows after switching to it before an item is revealed, so the switch
  /// reads as its own step.
  private static let revealPause = Duration.milliseconds(450)
  /// How long the keyboard takes to rise before a focused field is scrolled above it.
  private static let keyboardPause = Duration.milliseconds(400)
  /// Where the people sheet zooms from.
  private static let peopleSheetID = "people-sheet"

  @Bindable var draft: ReceiptDraft
  let showsSampleNotice: Bool
  let pages: ReceiptPagesEditor
  let onFlush: () async -> Void
  @State private var isEditing = false
  @State private var selectedItemID: ReceiptDraftItem.ID?
  @State private var selectedParticipantIDs: Set<ReceiptParticipant.ID> = []
  @State private var seededItemID: ReceiptDraftItem.ID?
  @State private var sweep: ReceiptItemSweep?
  @State private var itemRowFrames = ReceiptItemRowFrames()
  @State private var focusedItemID: ReceiptDraftItem.ID?
  /// An item the list scrolls to and then lifts into focus, once the receipt has shown.
  @State private var revealedItemID: ReceiptDraftItem.ID?
  @State private var isGroupSharePresented = false
  @State private var focusedRowFrame: CGRect?
  @State private var isFocusedItemPressed = false
  @State private var participantStripFrame: CGRect?
  @State private var selectedPage: ReceiptReviewPage
  /// Whether the receipt's list stays built while the payments page shows.
  @State private var keepsReceiptList = false
  @State private var isPeoplePresented = false
  @State private var viewedPerson: ViewedPerson?
  /// Bumped when a viewed person closes, since they may have been edited.
  @State private var peopleRevision = 0
  @State private var isPagesPresented = false
  /// Whether the receipt shows beside a second pane, on a display wide enough for both.
  @State private var showsPanes = false
  @State private var hasStarted = false
  @State private var isListAtTop = true
  @FocusState private var focusedField: ReceiptEditField?
  @State private var haptic = HapticEvent()
  @Namespace private var sheetTransition
  @Environment(\.contactClient) private var contactClient
  @Environment(\.peopleStorage) private var peopleStorage
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.receiptListStart) private var listStart

  init(
    draft: ReceiptDraft,
    showsSampleNotice: Bool,
    pages: ReceiptPagesEditor,
    startsInEditing: Bool,
    onFlush: @escaping () async -> Void
  ) {
    self.draft = draft
    self.showsSampleNotice = showsSampleNotice
    self.pages = pages
    self.onFlush = onFlush
    _isEditing = State(initialValue: startsInEditing)
    _selectedPage = State(initialValue: draft.isCompleted ? .payments : .receipt)
  }

  var body: some View {
    Group {
      if showsPanes {
        panes
      } else {
        reviewContent
          .scrollEdgeEffectHidden(true, for: .bottom)
          .receiptBottomBar { bottomBar }
          .overlay { itemFocus }
      }
    }
    .onGeometryChange(for: Bool.self) {
      PaneLayout.fits($0.size)
    } action: { fits in
      showsPanes = fits
    }
    // Editing ends with Done, which tidies what was typed and saves it.
    .navigationBarBackButtonHidden(isFocusing || isEditing)
    .tint(draft.backgroundStyle.accentColor(for: colorScheme))
    .navigationTitle(navigationTitle)
    .navigationBarTitleDisplayMode(.inline)
    .scrollDismissesKeyboard(.interactively)
    .dismissesKeyboardOnTap()
    .toolbar { receiptToolbar }
    .navigationDestination(item: $selectedItemID) { id in
      itemDestination(id: id)
    }
    .sheet(isPresented: $isPeoplePresented, onDismiss: finishManagingPeople) {
      ReceiptPeopleView(
        draft: draft,
        contactClient: contactClient,
        peopleStorage: peopleStorage
      )
      .navigationTransition(.zoom(sourceID: Self.peopleSheetID, in: sheetTransition))
    }
    .sheet(item: $viewedPerson, onDismiss: { peopleRevision += 1 }) { viewed in
      ReceiptPersonView(
        draft: draft,
        participantID: viewed.id,
        peopleStorage: peopleStorage,
        onRemove: removeParticipant)
    }
    .sheet(isPresented: $isPagesPresented) {
      ReceiptPagesView(receiptID: draft.id, editor: pages, style: draft.backgroundStyle)
    }
    .haptics(haptic)
    .sensoryFeedback(.success, trigger: draft.isCompleted) { wasCompleted, isCompleted in
      !wasCompleted && isCompleted
    }
    .task {
      if listStart == .groupShare, draft.isCompleted { isGroupSharePresented = true }
    }
    .task { await ReceiptCurrencyPicker.prepareCatalog() }
  }

  /// Both pages of a completed receipt stay built while switching, so a switch only changes which
  /// one shows: rebuilding a page stalls the frame that starts the switcher's animation. The
  /// receipt's list is let go once the payments page has settled, since hiding a list leaves its
  /// rows visible to accessibility.
  private var reviewContent: some View {
    ZStack {
      if !showsPayments || keepsReceiptList {
        receiptList
          .pageVisibility(!showsPayments)
      }
      if draft.isCompleted {
        requestsView
          .pageVisibility(showsPayments)
      }
    }
    .task(id: showsPayments) {
      guard showsPayments else {
        keepsReceiptList = true
        return
      }
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      keepsReceiptList = false
    }
  }

  private var requestsView: some View {
    ReceiptRequestsView(
      draft: draft,
      peopleStorage: peopleStorage,
      isGroupSharePresented: $isGroupSharePresented,
      onFlush: onFlush,
      peopleRevision: peopleRevision,
      sharesOverScreen: showsPanes,
      onAssignItems: revealFirstUnassignedItem,
      onOpenPerson: viewPerson,
      onRemove: removeParticipant
    )
  }

  private var showsPayments: Bool {
    !showsPanes && draft.isCompleted && selectedPage == .payments && !isEditing
  }

  /// The receipt and its people beside what they come to: the totals while it's split, the
  /// payments once it's done, or its photos while it's edited.
  private var panes: some View {
    // The items get the room while they're split, and share it evenly with the payments after.
    TwoPanes(primaryRatio: draft.isCompleted && !isEditing ? 0.5 : 0.6) {
      receiptList
        .scrollEdgeEffectHidden(true, for: .bottom)
        // A lifted item settles over the receipt's own pane, clear of a fold beside it.
        .overlay { itemFocus }
    } secondary: {
      Group {
        if isEditing {
          ReceiptPhotosPane(receiptID: draft.id, pages: pages.pages)
        } else if draft.isCompleted {
          requestsView
        } else {
          // Totals too tall for the pane, as at large text sizes, scroll under Done and fade
          // beneath it, and can still scroll clear of it.
          List {
            ReceiptTotalsSection(
              draft: draft,
              isEditing: false,
              focusedField: $focusedField,
              haptic: $haptic,
              onAddItem: addMissingItem
            )
          }
          .scrollContentBackground(.hidden)
          .receiptBottomBar { completionButton }
        }
      }
      .transition(.opacity)
    }
    .animation(.settle, value: draft.isCompleted)
    .animation(.settle, value: isEditing)
    .overlayPreferenceValue(GroupShareOverlayKey.self) { $0?.view }
  }

  /// Whether the totals show in their own pane, beside the receipt being split.
  private var showsTotalsBeside: Bool {
    showsPanes && !isEditing && !draft.isCompleted
  }

  private var receiptList: some View {
    ScrollViewReader { proxy in
      itemsList
        .task {
          // The list is built again when the panes first fit, and starting twice pushes the item
          // editor twice, which leaves the item rows unable to open it again on iPhone Duo.
          if !hasStarted {
            hasStarted = true
            if listStart == .firstItem, let item = draft.items.first { editItem(item.id) }
            if listStart == .selectingPerson,
              let person = draft.participants.first(where: { !$0.source.isCurrentUser })
            {
              selectedParticipantIDs = [person.id]
            }
          }
          guard let row = listStart.row else { return }
          // The list lays out its rows after it first appears, and builds the row it scrolls to
          // after that.
          do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
          proxy.scrollTo(row, anchor: .top)
          guard isEditing, case .typing(let field) = listStart else { return }
          do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
          focusedField = field
        }
        .keyboardNavigation($focusedField, through: editableFields, scrollingWith: proxy)
        .task(id: focusedField) {
          // The list leaves a field near its end under the keyboard, as one a row focuses when
          // it adds the field, and scrolling it just into view leaves it under the toolbar that
          // floats over the keyboard. It's centered above both once the keyboard is up.
          guard let field = focusedField, case .amount = field else { return }
          do { try await Task.sleep(for: Self.keyboardPause) } catch { return }
          withAnimation(.settle) { proxy.scrollTo(field, anchor: .center) }
        }
        .onChange(of: isEditing) { _, isEditing in
          // Runs before the fields are laid out, so isListAtTop is still where editing began.
          // Bringing the first field to the bottom of the screen scrolls past the top, which the
          // list stops at exactly.
          guard isEditing, isListAtTop else { return }
          withAnimation(.settle) { proxy.scrollTo(ReceiptEditField.merchant, anchor: .bottom) }
        }
        .task(id: revealedItemID) {
          guard let id = revealedItemID else { return }
          do { try await Task.sleep(for: Self.revealPause) } catch { return }
          guard selectedPage == .receipt, !isEditing, focusedItemID == nil else {
            revealedItemID = nil
            return
          }
          withAnimation(.settle) {
            proxy.scrollTo(id, anchor: .center)
          } completion: {
            revealedItemID = nil
            focusItem(id, isPressed: false)
          }
        }
    }
  }

  private var itemsList: some View {
    List {
      if showsSampleNotice {
        Section {
          Label("Sample data for interface development", systemImage: "hammer")
            .foregroundStyle(.secondary)
        }
      }

      if isEditing {
        receiptFields
      }

      ReceiptItemsSection(
        draft: draft,
        isEditing: isEditing,
        selectedParticipantIDs: $selectedParticipantIDs,
        seededItemID: $seededItemID,
        haptic: $haptic,
        focusedItemID: focusedItemID,
        isFocusPresented: isItemFocusPresented,
        rowFrames: itemRowFrames,
        onSelectItem: { selectedItemID = $0 },
        onFocusItem: focusItem,
        onFocusedRowFrameChange: { focusedRowFrame = $0 }
      )
      if !showsTotalsBeside {
        ReceiptTotalsSection(
          draft: draft,
          isEditing: isEditing,
          focusedField: $focusedField,
          haptic: $haptic,
          onAddItem: addMissingItem
        )
      }
    }
    .scrollContentBackground(.hidden)
    // Attached before the people bar, so a sweep starts only over the list.
    .gesture(
      TwoFingerSweepGesture(
        isEnabled: !selectedParticipantIDs.isEmpty && !isEditing && !isFocusing,
        onChanged: sweepItems(at:),
        onEnded: { sweep = nil }
      )
    )
    // Editing adds the receipt's fields above the items. Holding the top edge still lets them push
    // the items down; holding the items still instead places the fields by estimated height and
    // jumps once they're measured. The anchor only holds a list exactly at its top, and the
    // participant strip growing back after editing can leave it a pixel short, so a list within a
    // point of its top is scrolled there as editing begins.
    .defaultScrollAnchor(.top, for: .sizeChanges)
    .onScrollGeometryChange(for: Bool.self) { geometry in
      geometry.contentOffset.y <= -geometry.contentInsets.top + 1
    } action: { _, isAtTop in
      isListAtTop = isAtTop
    }
    .safeAreaBar(edge: .top) { participantStrip }
  }

  private var participantStrip: some View {
    // Editing collapses the bar rather than removing the strip, so the list rises with it and
    // the strip slides up behind the navigation bar instead of over it.
    ParticipantStrip(
      participants: draft.participants,
      amountsOwed: draft.splitCalculation.amountsOwed,
      currency: draft.displayCurrency,
      selectedParticipantIDs: selectedParticipantIDs,
      onSelect: toggleParticipantSelection,
      onManagePeople: { isPeoplePresented = true },
      personActions: ParticipantStrip.PersonActions(view: viewPerson, remove: removeParticipant),
      onClearSelection: clearParticipantSelection,
      addTransition: isFocusingItem ? nil : peopleSheetTransition
    )
    // Only a focused item needs the strip's frame, so it isn't tracked through every animation
    // that moves the strip, such as editing collapsing it.
    .onGeometryChange(for: CGRect?.self) { [isFocusingItem] proxy in
      isFocusingItem ? proxy.frame(in: .global) : nil
    } action: { frame in
      participantStripFrame = frame
    }
    .opacity(isItemFocusPresented ? 0 : 1)
    .transaction(value: isItemFocusPresented) { $0.animation = nil }
    .receiptTopBarPadding()
    .frame(height: isEditing ? 0 : nil, alignment: .bottom)
    .clipped()
    .allowsHitTesting(!isEditing)
    .accessibilityHidden(isEditing)
  }

  /// Done while the receipt is being split, then the switch between its items and payments. The
  /// switcher's glass is drawn by UIKit, so Done dematerializes and the switcher scales in rather
  /// than morphing. Editing slides the bar off-screen but keeps it in place: changing the bottom
  /// inset hides the rows under the bar until the change settles.
  private var bottomBar: some View {
    ZStack(alignment: .bottom) {
      GlassEffectContainer {
        if !draft.isCompleted {
          completionButton
        }
      }
      if draft.isCompleted {
        ReceiptPageSwitcher(
          selection: $selectedPage,
          tint: draft.backgroundStyle.accentColor(for: colorScheme)
        )
        // The tab bar draws the bar's margin below its capsule itself.
        .padding(.bottom, -ReceiptBottomBar.screenEdgeInset)
        .transition(.scale(scale: ReceiptPageSwitcher.entranceScale).combined(with: .opacity))
      }
    }
    .animation(.glassMorph, value: draft.isCompleted)
    .offset(y: isEditing || isFocusing ? Self.bottomBarExitDistance : 0)
    .allowsHitTesting(!isEditing && !isFocusing)
    .accessibilityHidden(isEditing || isFocusing)
  }

  @ViewBuilder
  private var itemFocus: some View {
    if let focusedItemID, let focusedRowFrame, let participantStripFrame {
      ReceiptItemFocusView(
        draft: draft,
        itemID: focusedItemID,
        rowFrame: focusedRowFrame,
        startsPressed: isFocusedItemPressed,
        stripFrame: participantStripFrame,
        stripSelection: selectedParticipantIDs,
        amountsOwed: draft.splitCalculation.amountsOwed,
        haptic: $haptic,
        onManagePeople: { isPeoplePresented = true },
        addTransition: peopleSheetTransition,
        onEdit: { editItem(focusedItemID) },
        onDismiss: endItemFocus
      )
      // The focus view animates its own arrival, starting over the views it copies.
      .transition(.identity)
    }
  }

  private var isFocusingItem: Bool { focusedItemID != nil }

  /// Whether an item is lifted out of its list, or the group breakdown is open over the payments page.
  private var isFocusing: Bool { focusedItemID != nil || isGroupSharePresented }

  private var isItemFocusPresented: Bool {
    focusedItemID != nil && focusedRowFrame != nil && participantStripFrame != nil
  }

  private var peopleSheetTransition: (id: AnyHashable, namespace: Namespace.ID) {
    (id: Self.peopleSheetID, namespace: sheetTransition)
  }

  private var completionButton: some View {
    ReceiptActionButton(
      title: "Done", systemImage: "checkmark", tint: draft.backgroundStyle.prominentColor
    ) {
      draft.complete()
      selectedPage = .payments
      Task { await onFlush() }
    }
    .accessibilityLabel("Ready for Payments")
    .accessibilityHint("Show payment requests for this receipt")
  }

  /// The fields typed in while editing, in the order they're listed.
  private var editableFields: [ReceiptEditField] {
    guard isEditing else { return [] }
    return [.merchant]
      + ReceiptTotalsSection.editableFields(of: draft)
      .map(ReceiptEditField.amount)
  }

  private var navigationTitle: String {
    if isEditing { return "Edit Receipt" }
    return draft.merchantName.merchantTitle
  }

  @ToolbarContentBuilder
  private var receiptToolbar: some ToolbarContent {
    if isEditing {
      ToolbarItem(placement: .confirmationAction) {
        Button("Done", systemImage: "checkmark", role: .confirm, action: finishEditing)
      }
    } else if !isFocusing {
      ToolbarTitleMenu {
        Button("Receipt Photos", systemImage: "doc.viewfinder") { isPagesPresented = true }
      }

      if !showsPayments {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Edit", systemImage: "pencil", action: beginEditing)
        }
      }
    }
  }

  private var receiptFields: some View {
    Section("Receipt") {
      TextField("Merchant", text: $draft.merchantName)
        .textContentType(.organizationName)
        .submitLabel(.next)
        .focused($focusedField, equals: .merchant)
        .id(ReceiptEditField.merchant)
      DatePicker("Date", selection: $draft.purchaseDate, displayedComponents: .date)
        .environment(\.timeZone, .gmt)
      NavigationLink {
        ReceiptCurrencyPicker(
          selection: $draft.currency,
          backgroundStyle: draft.backgroundStyle)
      } label: {
        LabeledContent {
          Text(draft.normalizedCurrency)
        } label: {
          Text("Currency")
            .receiptIssues(draft.issues(at: .currency))
        }
      }
      Button {
        isPagesPresented = true
      } label: {
        HStack {
          Text("Photos")
          Spacer()
          Text(pages.pages.count, format: .number)
            .foregroundStyle(.secondary)
          Image(systemName: "chevron.forward")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tertiary)
        }
      }
      .tint(.primary)
    }
  }

  private func itemBinding(for id: ReceiptDraftItem.ID) -> Binding<ReceiptDraftItem>? {
    guard let initialItem = draft.items.first(where: { $0.id == id }) else { return nil }
    return Binding(
      get: {
        draft.items.first(where: { $0.id == id }) ?? initialItem
      },
      set: { item in
        guard let index = draft.items.firstIndex(where: { $0.id == id }) else { return }
        draft.items[index] = item
      })
  }

  @ViewBuilder
  private func itemDestination(id: ReceiptDraftItem.ID) -> some View {
    if let item = itemBinding(for: id) {
      ReceiptItemEditorView(
        item: item,
        currency: draft.displayCurrency,
        splitPartCount: draft.splitParts(of: id).count,
        recombinedSharerNames: draft.recombinedSharers(of: id)?.map(\.displayName),
        onSplit: { count in
          draft.splitItem(id: id, into: count)
          haptic.play(.success)
        },
        onRecombine: {
          draft.recombineItem(id: id)
          haptic.play(.success)
        },
        onDelete: {
          draft.removeItem(id: id)
          haptic.play(.removal)
        })
    } else {
      ContentUnavailableView("Item Not Found", systemImage: "questionmark.square.dashed")
    }
  }

  private func beginEditing() {
    withAnimation(.settle) {
      isEditing = true
    }
  }

  /// Opens the receipt's editor on one item, as if it had been tapped while editing.
  private func editItem(_ id: ReceiptDraftItem.ID) {
    beginEditing()
    selectedItemID = id
  }

  /// Adds an item for what the items are short of the subtotal, and opens it to be named.
  private func addMissingItem(lineTotal: Money) {
    let id = withAnimation(.settle) { draft.addItem(lineTotal: lineTotal) }
    haptic.play(.selection)
    editItem(id)
  }

  /// Switches to the receipt and lifts the first item no one shares, ready to assign.
  private func revealFirstUnassignedItem() {
    guard let id = draft.firstUnassignedItemID else { return }
    selectedPage = .receipt
    revealedItemID = id
  }

  private func focusItem(_ id: ReceiptDraftItem.ID, isPressed: Bool) {
    guard !isEditing, focusedItemID == nil else { return }
    haptic.play(.lift)
    isFocusedItemPressed = isPressed
    withAnimation(.settle) {
      focusedItemID = id
    }
  }

  private func endItemFocus() {
    withAnimation(.settle) {
      focusedItemID = nil
      focusedRowFrame = nil
    }
  }

  private func toggleParticipantSelection(_ id: ReceiptParticipant.ID) {
    haptic.play(.selection)
    seededItemID = nil
    withAnimation(.selectionChange) {
      if selectedParticipantIDs.contains(id) {
        selectedParticipantIDs.remove(id)
      } else {
        selectedParticipantIDs.insert(id)
      }
    }
  }

  /// Extends a two-finger sweep to the item under the fingers, starting it on the first item they
  /// reach.
  private func sweepItems(at location: CGPoint) {
    guard let itemID = itemRowFrames.item(at: location) else { return }
    let updated: ReceiptItemSweep
    if var sweep {
      guard sweep.extend(to: itemID) else { return }
      updated = sweep
    } else if let started = ReceiptItemSweep(
      startingAt: itemID, in: draft.items, participantIDs: selectedParticipantIDs)
    {
      updated = started
    } else {
      return
    }
    sweep = updated
    seededItemID = nil
    haptic.play(.selection)
    withAnimation(.selectionChange) {
      draft.apply(updated)
    }
  }

  private func clearParticipantSelection() {
    haptic.play(.selection)
    seededItemID = nil
    withAnimation(.selectionChange) {
      selectedParticipantIDs = []
    }
  }

  private func viewPerson(_ id: ReceiptParticipant.ID) {
    viewedPerson = ViewedPerson(id: id)
  }

  private func removeParticipant(_ id: ReceiptParticipant.ID) {
    haptic.play(.removal)
    withAnimation(.selectionChange) {
      draft.removeParticipant(id: id)
    }
    removeMissingParticipantSelections()
    Task { await onFlush() }
  }

  private func removeMissingParticipantSelections() {
    let participantIDs = Set(draft.participants.map(\.id))
    seededItemID = nil
    withAnimation(.selectionChange) {
      selectedParticipantIDs.formIntersection(participantIDs)
    }
  }

  private func finishEditing() {
    draft.normalizeEditableFields()
    selectedItemID = nil
    withAnimation(.settle) {
      isEditing = false
    }
    Task { await onFlush() }
  }

  private func finishManagingPeople() {
    removeMissingParticipantSelections()
    Task { await onFlush() }
  }
}

private struct ViewedPerson: Identifiable {
  let id: ReceiptParticipant.ID
}

/// Where a receipt's list starts, so screenshots can show more than its first screen.
enum ReceiptListStart: Hashable {
  case top
  /// Scrolled to the totals.
  case totals
  /// Scrolled to `field`, typing in it when the receipt opens in editing.
  case typing(ReceiptEditField)
  /// Open to the first item's editor.
  case firstItem
  /// At the top, with the first person besides the owner selected to assign items to.
  case selectingPerson
  /// On a completed receipt's payments, with the group breakdown open.
  case groupShare

  /// The row the list scrolls to, or `nil` when it starts at the top.
  fileprivate var row: ReceiptEditField? {
    switch self {
    case .top, .firstItem, .selectingPerson, .groupShare: nil
    case .totals: ReceiptTotalsSection.scrollID
    case .typing(let field): field
    }
  }
}

extension EnvironmentValues {
  @Entry var receiptListStart = ReceiptListStart.top
}

extension View {
  /// Shows or hides one page of a receipt without removing it, so switching back is immediate.
  /// The switch is a cut: fading would smear the pages' glass and scroll edge effects.
  fileprivate func pageVisibility(_ isVisible: Bool) -> some View {
    opacity(isVisible ? 1 : 0)
      .allowsHitTesting(isVisible)
      .accessibilityHidden(!isVisible)
  }
}
