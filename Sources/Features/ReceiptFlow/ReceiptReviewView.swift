import ReceiptKit
import SplitKit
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

  @Bindable var editor: ReceiptEditor
  let showsSampleNotice: Bool
  let pages: ReceiptPagesEditor
  let onFlush: () async -> Void
  @State private var isEditing = false
  @State private var selectedItemID: ReceiptDraftItem.ID?
  @State private var assignment = ReceiptAssignment()
  @State private var itemRowFrames = ReceiptItemRowFrames()
  @State private var lifted = LiftedItem()
  /// An item the list scrolls to and then lifts into focus, once the receipt has shown.
  @State private var revealedItemID: ReceiptDraftItem.ID?
  @State private var isGroupSharePresented = false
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
  @Environment(AppServices.self) private var services
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.receiptListStart) private var listStart

  init(
    editor: ReceiptEditor,
    showsSampleNotice: Bool,
    pages: ReceiptPagesEditor,
    startsInEditing: Bool,
    onFlush: @escaping () async -> Void
  ) {
    self.editor = editor
    self.showsSampleNotice = showsSampleNotice
    self.pages = pages
    self.onFlush = onFlush
    _isEditing = State(initialValue: startsInEditing)
    _selectedPage = State(initialValue: editor.draft.isCompleted ? .payments : .receipt)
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
    .tint(editor.draft.backgroundStyle.accentColor(for: colorScheme))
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
        editor: editor,
        contactClient: services.contacts,
        peopleStorage: services.people
      )
      .navigationTransition(.zoom(sourceID: Self.peopleSheetID, in: sheetTransition))
    }
    .sheet(item: $viewedPerson, onDismiss: { peopleRevision += 1 }) { viewed in
      ReceiptPersonView(
        editor: editor,
        participantID: viewed.id,
        peopleStorage: services.people,
        onRemove: removeParticipant)
    }
    .sheet(isPresented: $isPagesPresented) {
      ReceiptPagesView(
        receiptID: editor.draft.id, editor: pages, style: editor.draft.backgroundStyle)
    }
    .haptics(haptic)
    .sensoryFeedback(.success, trigger: editor.draft.isCompleted) { wasCompleted, isCompleted in
      !wasCompleted && isCompleted
    }
    .task {
      if listStart == .groupShare, editor.draft.isCompleted { isGroupSharePresented = true }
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
      if editor.draft.isCompleted {
        requestsView
          .pageVisibility(showsPayments)
      }
    }
    .task(id: showsPayments) {
      guard showsPayments else {
        keepsReceiptList = true
        return
      }
      guard await Task.pause(for: .seconds(1)) else { return }
      keepsReceiptList = false
    }
  }

  private var requestsView: some View {
    ReceiptRequestsView(
      editor: editor,
      peopleStorage: services.people,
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
    !showsPanes && editor.draft.isCompleted && selectedPage == .payments && !isEditing
  }

  /// The receipt and its people beside what they come to: the totals while it's split, the
  /// payments once it's done, or its photos while it's edited.
  private var panes: some View {
    // The items get the room while they're split, and share it evenly with the payments after.
    TwoPanes(primaryRatio: editor.draft.isCompleted && !isEditing ? 0.5 : 0.6) {
      receiptList
        .scrollEdgeEffectHidden(true, for: .bottom)
        // A lifted item settles over the receipt's own pane, clear of a fold beside it.
        .overlay { itemFocus }
    } secondary: {
      Group {
        if isEditing {
          ReceiptPhotosPane(receiptID: editor.draft.id, pages: pages.pages)
        } else if editor.draft.isCompleted {
          requestsView
        } else {
          // Totals too tall for the pane, as at large text sizes, scroll under Done and fade
          // beneath it, and can still scroll clear of it.
          List {
            ReceiptTotalsSection(
              editor: editor,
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
    .animation(.settle, value: editor.draft.isCompleted)
    .animation(.settle, value: isEditing)
    .overlayPreferenceValue(GroupShareOverlayKey.self) { $0?.view }
  }

  /// Whether the totals show in their own pane, beside the receipt being split.
  private var showsTotalsBeside: Bool {
    showsPanes && !isEditing && !editor.draft.isCompleted
  }

  private var receiptList: some View {
    ScrollViewReader { proxy in
      itemsList
        .task {
          // The list is built again when the panes first fit, and starting twice pushes the item
          // editor twice, which leaves the item rows unable to open it again on iPhone Duo.
          if !hasStarted {
            hasStarted = true
            if listStart == .firstItem, let item = editor.draft.items.first { editItem(item.id) }
            if listStart == .selectingPeople {
              let others = editor.draft.participants.filter { !$0.source.isCurrentUser }
              for person in others.prefix(2) { assignment.toggle(person.id) }
            }
          }
          guard let row = listStart.row else { return }
          // The list lays out its rows after it first appears, and builds the row it scrolls to
          // after that.
          guard await Task.pause(for: .milliseconds(100)) else { return }
          proxy.scrollTo(row, anchor: .top)
          guard isEditing, case .typing(let field) = listStart else { return }
          guard await Task.pause(for: .milliseconds(200)) else { return }
          focusedField = field
        }
        .keyboardNavigation($focusedField, through: editableFields, scrollingWith: proxy)
        .task(id: focusedField) {
          // The list leaves a field near its end under the keyboard, as one a row focuses when
          // it adds the field, and scrolling it just into view leaves it under the toolbar that
          // floats over the keyboard. It's centered above both once the keyboard is up.
          guard let field = focusedField, case .amount = field else { return }
          guard await Task.pause(for: Self.keyboardPause) else { return }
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
          guard await Task.pause(for: Self.revealPause) else { return }
          guard selectedPage == .receipt, !isEditing, !lifted.isActive else {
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
        editor: editor,
        isEditing: isEditing,
        assignment: $assignment,
        haptic: $haptic,
        focusedItemID: lifted.id,
        isFocusPresented: lifted.isShown,
        rowFrames: itemRowFrames,
        onSelectItem: { selectedItemID = $0 },
        onFocusItem: focusItem,
        onFocusedRowFrameChange: { lifted.rowFrame = $0 }
      )
      if !showsTotalsBeside {
        ReceiptTotalsSection(
          editor: editor,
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
        isEnabled: assignment.hasSelection && !isEditing && !isFocusing,
        onChanged: sweepItems(at:),
        onEnded: { assignment.endSweep() }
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
      participants: editor.draft.participants,
      amountsOwed: editor.splitCalculation.amountsOwed,
      currency: editor.draft.displayCurrency,
      selectedParticipantIDs: assignment.participantIDs,
      onSelect: toggleParticipantSelection,
      onManagePeople: { isPeoplePresented = true },
      personActions: ParticipantStrip.PersonActions(view: viewPerson, remove: removeParticipant),
      onClearSelection: clearParticipantSelection,
      addTransition: lifted.isActive ? nil : peopleSheetTransition
    )
    // Only a focused item needs the strip's frame, so it isn't tracked through every animation
    // that moves the strip, such as editing collapsing it.
    .onGeometryChange(for: CGRect?.self) { [isLifting = lifted.isActive] proxy in
      isLifting ? proxy.frame(in: .global) : nil
    } action: { frame in
      lifted.stripFrame = frame
    }
    .opacity(lifted.isShown ? 0 : 1)
    .transaction(value: lifted.isShown) { $0.animation = nil }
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
        if !editor.draft.isCompleted {
          completionButton
        }
      }
      if editor.draft.isCompleted {
        ReceiptPageSwitcher(
          selection: $selectedPage,
          tint: editor.draft.backgroundStyle.accentColor(for: colorScheme)
        )
        // The tab bar draws the bar's margin below its capsule itself.
        .padding(.bottom, -ReceiptBottomBar.screenEdgeInset)
        .transition(.scale(scale: ReceiptPageSwitcher.entranceScale).combined(with: .opacity))
      }
    }
    .animation(.glassMorph, value: editor.draft.isCompleted)
    .offset(y: isEditing || isFocusing ? Self.bottomBarExitDistance : 0)
    .allowsHitTesting(!isEditing && !isFocusing)
    .accessibilityHidden(isEditing || isFocusing)
  }

  @ViewBuilder
  private var itemFocus: some View {
    if let itemID = lifted.id, let rowFrame = lifted.rowFrame, let stripFrame = lifted.stripFrame {
      ReceiptItemFocusView(
        editor: editor,
        itemID: itemID,
        rowFrame: rowFrame,
        startsPressed: lifted.startsPressed,
        stripFrame: stripFrame,
        stripSelection: assignment.participantIDs,
        amountsOwed: editor.splitCalculation.amountsOwed,
        haptic: $haptic,
        onManagePeople: { isPeoplePresented = true },
        addTransition: peopleSheetTransition,
        onEdit: { editItem(itemID) },
        onDismiss: endItemFocus
      )
      // The focus view animates its own arrival, starting over the views it copies.
      .transition(.identity)
    }
  }

  /// Whether an item is lifted out of its list, or the group breakdown is open over the payments
  /// page.
  private var isFocusing: Bool { lifted.isActive || isGroupSharePresented }

  private var peopleSheetTransition: (id: AnyHashable, namespace: Namespace.ID) {
    (id: Self.peopleSheetID, namespace: sheetTransition)
  }

  private var completionButton: some View {
    ReceiptActionButton(
      title: "Done", systemImage: "checkmark", tint: editor.draft.backgroundStyle.prominentColor
    ) {
      editor.draft.complete()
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
      + ReceiptTotalsSection.editableFields(of: editor.draft)
      .map(ReceiptEditField.amount)
  }

  private var navigationTitle: String {
    if isEditing { return "Edit Receipt" }
    return editor.draft.merchantName.merchantTitle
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
      TextField("Merchant", text: $editor.draft.merchantName)
        .textContentType(.organizationName)
        .submitLabel(.next)
        .focused($focusedField, equals: .merchant)
        .id(ReceiptEditField.merchant)
      DatePicker("Date", selection: $editor.draft.purchaseDate, displayedComponents: .date)
        .environment(\.timeZone, .gmt)
      NavigationLink {
        ReceiptCurrencyPicker(
          selection: $editor.draft.currency,
          backgroundStyle: editor.draft.backgroundStyle)
      } label: {
        LabeledContent {
          Text(editor.draft.normalizedCurrency)
        } label: {
          Text("Currency")
            .receiptIssues(editor.issues(at: .currency))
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
    guard let initialItem = editor.draft.items.first(where: { $0.id == id }) else { return nil }
    return Binding(
      get: {
        editor.draft.items.first(where: { $0.id == id }) ?? initialItem
      },
      set: { item in
        guard let index = editor.draft.items.firstIndex(where: { $0.id == id }) else { return }
        editor.draft.items[index] = item
      })
  }

  @ViewBuilder
  private func itemDestination(id: ReceiptDraftItem.ID) -> some View {
    if let item = itemBinding(for: id) {
      ReceiptItemEditorView(
        item: item,
        currency: editor.draft.displayCurrency,
        splitPartCount: editor.draft.splitParts(of: id).count,
        recombinedSharerNames: editor.draft.recombinedSharers(of: id)?.map(\.displayName),
        onSplit: { count in
          editor.draft.splitItem(id: id, into: count)
          haptic.play(.success)
        },
        onRecombine: {
          editor.draft.recombineItem(id: id)
          haptic.play(.success)
        },
        onDelete: {
          editor.draft.removeItem(id: id)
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
    let id = withAnimation(.settle) { editor.draft.addItem(lineTotal: lineTotal) }
    haptic.play(.selection)
    editItem(id)
  }

  /// Switches to the receipt and lifts the first item no one shares, ready to assign.
  private func revealFirstUnassignedItem() {
    guard let id = editor.draft.firstUnassignedItemID else { return }
    selectedPage = .receipt
    revealedItemID = id
  }

  private func focusItem(_ id: ReceiptDraftItem.ID, isPressed: Bool) {
    guard !isEditing, !lifted.isActive else { return }
    haptic.play(.lift)
    withAnimation(.settle) {
      lifted.lift(id, isPressed: isPressed)
    }
  }

  private func endItemFocus() {
    withAnimation(.settle) {
      lifted.drop()
    }
  }

  private func toggleParticipantSelection(_ id: ReceiptParticipant.ID) {
    haptic.play(.selection)
    withAnimation(.selectionChange) {
      assignment.toggle(id)
    }
  }

  /// Extends a two-finger sweep to the item under the fingers, starting it on the first item they
  /// reach.
  private func sweepItems(at location: CGPoint) {
    guard let itemID = itemRowFrames.item(at: location) else { return }
    let swept = withAnimation(.selectionChange) {
      assignment.sweep(to: itemID, in: &editor.draft)
    }
    if swept { haptic.play(.selection) }
  }

  private func clearParticipantSelection() {
    haptic.play(.selection)
    withAnimation(.selectionChange) {
      assignment.clear()
    }
  }

  private func viewPerson(_ id: ReceiptParticipant.ID) {
    viewedPerson = ViewedPerson(id: id)
  }

  private func removeParticipant(_ id: ReceiptParticipant.ID) {
    haptic.play(.removal)
    withAnimation(.selectionChange) {
      editor.draft.removeParticipant(id: id)
    }
    removeMissingParticipantSelections()
    Task { await onFlush() }
  }

  private func removeMissingParticipantSelections() {
    withAnimation(.selectionChange) {
      assignment.keep(editor.draft.participants)
    }
  }

  private func finishEditing() {
    editor.draft.normalizeEditableFields()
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
  /// At the top, with the first two people besides the owner selected to assign items to.
  case selectingPeople
  /// On a completed receipt's payments, with the group breakdown open.
  case groupShare

  /// The row the list scrolls to, or `nil` when it starts at the top.
  fileprivate var row: ReceiptEditField? {
    switch self {
    case .top, .firstItem, .selectingPeople, .groupShare: nil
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
