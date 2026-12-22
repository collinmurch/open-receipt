import Foundation
import ReceiptKit

/// A receipt as it's reviewed, edited, and split: what was read or typed, who's on it, and the
/// rules that keep its amounts adding up as it changes. It's a value, so two drafts compare equal
/// exactly when nothing about the receipt differs.
public nonisolated struct ReceiptDraft: Equatable, Sendable {
  public let id: UUID
  public let backgroundStyle: ReceiptBackgroundStyle
  /// What the person chose for receipts when the draft was made.
  public let preferences: ReceiptPreferences
  public var merchantName: String
  public var date: String
  /// The subtotal printed on the receipt or entered, or `nil` when it's calculated from the
  /// items. Zero counts as calculated: it's only kept while the field is typed into, so the field
  /// shows what was typed until editing ends.
  public var enteredSubtotal: Money? { didSet { endTyping() } }
  public var adjustments: ReceiptTotalAdjustments {
    didSet {
      if !adjustments.contains(.tip) { tipPercentage = nil }
      if !adjustments.contains(.savings) { savingsPercentageChoice = nil }
      endTyping()
    }
  }
  /// The total printed on the receipt or entered, or `nil` when it's calculated from the
  /// subtotal and adjustments. Zero counts as calculated, as with `enteredSubtotal`.
  public var enteredTotal: Money? {
    didSet {
      endTyping()
      followPercentages()
    }
  }
  public var currency: String {
    didSet {
      endTyping()
      followPercentages()
    }
  }
  public var payment: ReceiptPayment?
  public var items: [ReceiptDraftItem] {
    didSet {
      endTyping()
      followPercentages()
    }
  }
  public var adjustmentSplitMethod: ReceiptAdjustmentSplitMethod { didSet { endTyping() } }
  /// The order tax, tip, and savings are listed in. The tip is a percentage of the subtotal with
  /// whatever is listed above it. Change it with `setAdjustmentOrder(_:)` so a tip chosen as a
  /// percentage follows its new base.
  public private(set) var adjustmentOrder: [ReceiptTotalAdjustment]
  /// The percentage of `tipBaseAmount` the tip was chosen as, which it follows as the base
  /// changes. `nil` for a tip entered as an amount or read from the receipt.
  public private(set) var tipPercentage: Int?
  /// The percentage of the subtotal the savings were entered as, which they follow as the
  /// subtotal changes. `nil` for savings entered as an amount or read from the receipt.
  private(set) var savingsPercentageChoice: Double?
  public private(set) var isCompleted: Bool
  /// The tax and tip still to ask about, in the order they're asked.
  public private(set) var unconfirmedAdjustments: [ReceiptTotalAdjustment]
  public private(set) var participants: [ReceiptParticipant] { didSet { endTyping() } }
  /// The person on the receipt who paid it, when it wasn't the person using the app. `nil` when it
  /// was, so there's one way to say so. Change it with `setPayer(_:)`.
  public private(set) var payerID: ReceiptParticipant.ID?
  /// The amount being typed into and how the receipt balanced when typing began. Any change
  /// besides typing into it ends the typing.
  public private(set) var typing: AmountTyping?

  /// An amount field being typed into, and how the receipt balanced when typing began.
  public struct AmountTyping: Equatable, Sendable {
    public let field: ReceiptAmountField
    public let balance: ReceiptBalance
  }

  /// A draft of a receipt just read or started, split and ordered as `preferences` say unless
  /// `adjustmentOrder` is given. The app passes the person's own preferences.
  public init(
    receipt: ParsedReceipt,
    id: UUID = UUID(),
    owner: ReceiptOwner? = nil,
    backgroundStyle: ReceiptBackgroundStyle = .random(),
    preferences: ReceiptPreferences = .standard,
    adjustmentOrder: [ReceiptTotalAdjustment]? = nil
  ) {
    self.id = id
    self.backgroundStyle = backgroundStyle
    self.preferences = preferences
    merchantName = receipt.merchantName
    date = receipt.date
    enteredSubtotal = receipt.subtotal != 0 ? receipt.subtotal : nil
    adjustments = ReceiptTotalAdjustments(
      tax: receipt.tax,
      tip: receipt.tip,
      savings: receipt.savings)
    enteredTotal = receipt.total != 0 ? receipt.total : nil
    currency = receipt.currency
    payment = receipt.payment
    items = receipt.items.map { ReceiptDraftItem(item: $0) }
    adjustmentSplitMethod = preferences.adjustmentSplitMethod
    self.adjustmentOrder =
      adjustmentOrder ?? ReceiptTotalAdjustment.order(tipBase: preferences.tipBase)
    isCompleted = false
    unconfirmedAdjustments = []
    participants = [.currentUser(owner: owner)]
  }

  /// A draft from a new recognition of `previous`'s receipt. People, who paid, colors, the split
  /// method, the adjustments' order, and an entered tip carry over, the tip as the percentage it
  /// was chosen as; items, printed totals, and assignments are replaced.
  public init(receipt: ParsedReceipt, replacing previous: ReceiptDraft) {
    self.init(
      receipt: receipt, id: previous.id, backgroundStyle: previous.backgroundStyle,
      preferences: previous.preferences, adjustmentOrder: previous.adjustmentOrder)
    adjustmentSplitMethod = previous.adjustmentSplitMethod
    participants = previous.participants
    payerID = previous.payerID
    guard !adjustments.contains(.tip), let tip = previous.adjustments[.tip] else { return }
    if let percentage = previous.tipPercentage {
      setTipPercentage(percentage)
    } else {
      addAdjustment(.tip, amount: tip)
    }
  }

  /// The draft `document` stores. Receipts saved before a later version of the app keep reading
  /// the way they were saved: a zero subtotal or total is calculated, a tip from before tips
  /// followed a percentage takes the suggested one it comes to, and a missing order follows the
  /// tip setting.
  public init(document: ReceiptDocument, preferences: ReceiptPreferences = .standard) throws {
    guard let receipt = document.receipt, let split = document.split else {
      throw ReceiptDocumentError.missingReceipt
    }
    var adjustments = ReceiptTotalAdjustments()
    for adjustment in receipt.amounts.adjustments {
      adjustments[adjustment.kind] = adjustment.kind.signed(try adjustment.amount.requiredMoney())
    }
    let assignments = Dictionary(
      uniqueKeysWithValues: split.itemAssignments.map { ($0.itemID, Set($0.participantIDs)) })

    id = document.id
    backgroundStyle = document.presentation.backgroundStyle
    self.preferences = preferences
    merchantName = receipt.merchant.name
    date = receipt.transaction.localDate
    enteredSubtotal = try receipt.amounts.entered(.subtotal)
    self.adjustments = adjustments
    enteredTotal = try receipt.amounts.entered(.total)
    currency = receipt.currency
    payment = receipt.payment.map(ReceiptPayment.init)
    items = try receipt.items.map { item in
      try ReceiptDraftItem(item, participantIDs: assignments[item.id, default: []])
    }
    adjustmentSplitMethod = split.adjustmentMethod
    adjustmentOrder =
      split.adjustmentOrder.flatMap(ReceiptTotalAdjustment.validOrder)
      ?? ReceiptTotalAdjustment.order(tipBase: preferences.tipBase)
    let hasTip = adjustments.contains(.tip)
    tipPercentage = hasTip ? split.tipPercentage.flatMap { $0 > 0 ? $0 : nil } : nil
    savingsPercentageChoice =
      adjustments.contains(.savings)
      ? split.savingsPercentage.flatMap { $0.isFinite ? min(max($0, 0), 100) : nil } : nil
    isCompleted = document.presentation.isCompleted
    unconfirmedAdjustments = document.presentation.unconfirmedAdjustments ?? []
    participants = split.participants.map(ReceiptParticipant.init)
    setPayer(split.payerID)
    if hasTip, split.tipPercentage == nil { tipPercentage = suggestedTipPercentage }
  }
}

// MARK: - Amounts

nonisolated extension ReceiptDraft {
  /// The tax. Setting it moves a total that added up along with it, as do `tip` and `savings`.
  public var tax: Money {
    get { adjustments[.tax] ?? 0 }
    set { keepingBalance(.adjustment(.tax)) { $0.adjustments[.tax] = newValue } }
  }

  /// The tip. Setting it enters it as an amount, which no longer follows a percentage.
  public var tip: Money {
    get { adjustments[.tip] ?? 0 }
    set {
      tipPercentage = nil
      keepingBalance(.adjustment(.tip)) { $0.adjustments[.tip] = newValue }
    }
  }

  /// The savings. Setting them enters them as an amount, which no longer follows a percentage.
  public var savings: Money {
    get { adjustments[.savings] ?? 0 }
    set {
      savingsPercentageChoice = nil
      keepingBalance(.adjustment(.savings)) { $0.adjustments[.savings] = newValue }
    }
  }

  /// The savings as a percentage of the subtotal, at most all of it. Setting it makes the savings
  /// follow the subtotal at that percentage.
  public var savingsPercentage: Double {
    get {
      if let savingsPercentageChoice { return savingsPercentageChoice }
      let subtotal = subtotal
      guard subtotal > 0 else { return 0 }
      return (savings * 100).fraction(of: subtotal)
    }
    set {
      let percentage = min(max(newValue, 0), 100)
      keepingBalance(.adjustment(.savings)) { draft in
        draft.adjustments.add(.savings)
        draft.savingsPercentageChoice = percentage
        draft.adjustments[.savings] = draft.savingsAmount(percentage)
      }
    }
  }

  /// Whether the savings follow the subtotal as a percentage. Turning it off keeps their amount
  /// as an entered one; turning it on keeps the percentage they come to now.
  public var isSavingsPercentage: Bool {
    get { savingsPercentageChoice != nil }
    set {
      guard newValue != isSavingsPercentage else { return }
      savingsPercentageChoice = newValue ? savingsPercentage : nil
    }
  }

  /// Chooses the tip as `percentage` of `tipBaseAmount`, adding one if there's none, so it
  /// follows the base from then on. `nil` keeps the tip's amount as an entered one. A total that
  /// added up follows the tip.
  public mutating func setTipPercentage(_ percentage: Int?) {
    guard percentage != tipPercentage else { return }
    guard let percentage else {
      tipPercentage = nil
      return
    }
    keepingBalance { draft in
      draft.adjustments.add(.tip)
      draft.tipPercentage = percentage
    }
  }

  /// Lists the adjustments in `order`. A tip chosen as a percentage becomes that percentage of
  /// its new base; any other tip keeps its amount.
  public mutating func setAdjustmentOrder(_ order: [ReceiptTotalAdjustment]) {
    guard order != adjustmentOrder, ReceiptTotalAdjustment.validOrder(order) != nil else { return }
    keepingBalance { $0.adjustmentOrder = order }
  }

  /// Enters the subtotal, which an entered total that added up follows. `nil` calculates it from
  /// the items from now on.
  public mutating func setSubtotal(_ amount: Money?) {
    keepingBalance(.subtotal) { $0.enteredSubtotal = amount }
  }

  /// Enters the subtotal without moving an entered total, as when matching it to the items.
  /// Savings and a tip chosen as percentages still follow it.
  mutating func matchSubtotal(_ amount: Money?) {
    enteredSubtotal = amount
    followPercentages()
  }

  /// Enters the total, or calculates it from the subtotal and adjustments from now on when it's
  /// `nil`.
  public mutating func setTotal(_ amount: Money?) {
    enteredTotal = amount
  }

  /// Adds `adjustment` at `amount`, or sets it to `amount` when the receipt has it. A tip is
  /// entered as an amount.
  public mutating func addAdjustment(_ adjustment: ReceiptTotalAdjustment, amount: Money = 0) {
    if adjustment == .tip { setTipPercentage(nil) }
    keepingBalance { draft in
      draft.adjustments.add(adjustment)
      draft.adjustments[adjustment] = amount
    }
  }

  public mutating func removeAdjustment(_ adjustment: ReceiptTotalAdjustment) {
    keepingBalance { $0.adjustments.remove(adjustment) }
  }

  /// Makes `change`, keeping an entered total that added up adding up: a receipt whose amounts
  /// were right has its total follow a new tax, tip, savings, or subtotal, as when a tip is left
  /// after the receipt was printed. A total that didn't add up is left as printed, since the
  /// change may be what fixes it. A calculated total follows every change on its own. A change
  /// typed into `field` is judged by how the receipt balanced when typing began, and savings and
  /// a tip chosen as percentages follow their bases.
  mutating func keepingBalance(
    _ field: ReceiptAmountField? = nil, _ change: (inout ReceiptDraft) -> Void
  ) {
    let typing = typing.flatMap { $0.field == field ? $0 : nil }
    defer { self.typing = typing }
    let before = typing?.balance ?? balance
    let tipPlacement = tipPlacement(for: tipPercentage)
    change(&self)
    let follows = before.totalDifferenceUnits == 0
    followSavingsBase()
    followTipBase(at: follows ? tipPlacement : nil)
    guard follows else { return }
    let after = ReceiptBalance(splitInput, placement: before.placement)
    if after.totalDifferenceUnits != 0 {
      enteredTotal = after.calculatedTotal
    }
  }

  /// Makes savings and a tip chosen as percentages follow what they're percentages of.
  mutating func followPercentages() {
    followSavingsBase()
    followTipBase()
  }

  /// Sets savings chosen as a percentage to that percentage of the subtotal.
  private mutating func followSavingsBase() {
    guard let savingsPercentageChoice else { return }
    let amount = savingsAmount(savingsPercentageChoice)
    if adjustments[.savings] != amount { adjustments[.savings] = amount }
  }

  /// Sets a tip chosen as a percentage to that percentage of its base, reading savings at
  /// `placement`, or where `tipPlacement(for:)` reads them when it's `nil`.
  private mutating func followTipBase(at placement: ReceiptBalance.SavingsPlacement? = nil) {
    guard let tipPercentage else { return }
    let amount = tipAmount(tipPercentage, at: placement ?? tipPlacement(for: tipPercentage))
    if adjustments[.tip] != amount { adjustments[.tip] = amount }
  }

  /// Starts typing into `field`. Until `endEditing()` or any other change, whether the total
  /// follows each change to it is decided by how the receipt balanced now, so an amount that adds
  /// up partway through typing doesn't move a printed total that didn't.
  public mutating func beginEditing(_ field: ReceiptAmountField) {
    settleClearedAmounts(except: field)
    typing = AmountTyping(field: field, balance: balance)
  }

  public mutating func endEditing() {
    settleClearedAmounts()
    typing = nil
  }

  /// Turns a subtotal or total typed down to zero back into a calculated one, once it's no longer
  /// being typed into.
  private mutating func settleClearedAmounts(except field: ReceiptAmountField? = nil) {
    if field != .subtotal, enteredSubtotal == 0 { enteredSubtotal = nil }
    if field != .total, enteredTotal == 0 { enteredTotal = nil }
  }

  /// Ends typing into an amount, since something else changed.
  private mutating func endTyping() {
    if typing != nil { typing = nil }
  }
}

// MARK: - Questions and completion

nonisolated extension ReceiptDraft {
  /// Asks about the tax and tip a read didn't find. A read that found no items has nothing to
  /// work them out from, so it asks nothing and the receipt opens to be fixed.
  public mutating func askAboutMissingAdjustments() {
    guard itemsTotal > 0 else {
      unconfirmedAdjustments = []
      return
    }
    unconfirmedAdjustments = ReceiptTotalAdjustment.confirmable.filter {
      !adjustments.contains($0)
    }
  }

  /// Records `amount` of `adjustment` and stops asking about it. A total that added up keeps
  /// adding up, so a tip left after the receipt was printed raises it.
  public mutating func confirm(_ adjustment: ReceiptTotalAdjustment, amount: Money) {
    addAdjustment(adjustment, amount: amount)
    stopAsking(about: adjustment)
  }

  /// Records a tip of `percentage` and stops asking about it.
  public mutating func confirmTip(percentage: Int) {
    setTipPercentage(percentage)
    stopAsking(about: .tip)
  }

  /// Stops asking about `adjustment` without recording an amount, for a receipt that has none.
  public mutating func stopAsking(about adjustment: ReceiptTotalAdjustment) {
    unconfirmedAdjustments.removeAll { $0 == adjustment }
  }

  public mutating func complete() {
    isCompleted = true
  }

  /// Trims what was typed, assigning only fields that change so an untouched receipt stays equal.
  public mutating func normalizeEditableFields() {
    let merchantName = merchantName.trimmed
    if merchantName != self.merchantName { self.merchantName = merchantName }
    let date = date.trimmed
    if date != self.date { self.date = date }
    let currency = normalizedCurrency
    if currency != self.currency { self.currency = currency }
    let items = items.map { item in
      var item = item
      item.description = item.description.trimmed
      return item
    }
    if items != self.items { self.items = items }
  }
}

// MARK: - People

nonisolated extension ReceiptDraft {
  public var currentUser: ReceiptParticipant? {
    participants.first { $0.source.isCurrentUser }
  }

  public func participant(forPersonID id: Person.ID) -> ReceiptParticipant? {
    participants.first { $0.personID == id }
  }

  public func participant(forContactIdentifier identifier: String) -> ReceiptParticipant? {
    participants.first { $0.source == .contact(identifier: identifier) }
  }

  public func participants(assignedTo item: ReceiptDraftItem) -> [ReceiptParticipant] {
    participants.filter { item.participantIDs.contains($0.id) }
  }

  /// Adds `person`, or renames them when they're on the receipt already.
  @discardableResult
  public mutating func addPerson(_ person: Person) -> ReceiptParticipant {
    if let index = participants.firstIndex(where: { $0.personID == person.id }) {
      if participants[index].displayName != person.displayName {
        participants[index].displayName = person.displayName
      }
      return participants[index]
    }
    let participant = ReceiptParticipant(
      id: UUID(),
      personID: person.id,
      source: person.contactIdentifier.map(ReceiptParticipant.Source.contact) ?? .manual,
      displayName: person.displayName)
    participants.append(participant)
    return participant
  }

  /// Who paid the receipt: whoever `setPayer(_:)` chose, else the person using the app.
  public var payer: ReceiptParticipant? { otherPayer ?? currentUser }

  /// Who paid the receipt, when it wasn't the person using the app.
  public var otherPayer: ReceiptParticipant? {
    participants.first { $0.id == payerID }
  }

  /// Makes the person `id` names the one who paid the receipt. The person using the app paid when
  /// it's `nil` or names no one on the receipt. Who paid changes who is owed, never the shares.
  public mutating func setPayer(_ id: ReceiptParticipant.ID?) {
    payerID = participants.first { $0.id == id && !$0.source.isCurrentUser }?.id
  }

  /// What to say before `id` becomes the one who paid, when money may already be moving to or
  /// from whoever is down as having paid now. `nil` when nothing has been sent.
  public func payerChangeWarning(to id: ReceiptParticipant.ID) -> String? {
    guard payer?.id != id else { return nil }
    let sent: String
    if let otherPayer {
      guard otherPayer.lastPaidAt != nil else { return nil }
      sent = "You’ve already opened a payment to \(otherPayer.displayName)."
    } else {
      let names = participants.filter { $0.lastRequestedAt != nil }.map(\.displayName)
      guard !names.isEmpty else { return nil }
      sent = "You’ve already requested money from \(names.formatted())."
    }
    return "\(sent) Changing who paid doesn’t cancel that."
  }

  /// Removes someone besides the person using the app, and their part of every item. When they
  /// paid, the person using the app has paid instead.
  public mutating func removeParticipant(id: ReceiptParticipant.ID) {
    guard let participant = participants.first(where: { $0.id == id }),
      !participant.source.isCurrentUser
    else { return }
    participants.removeAll { $0.id == id }
    if payerID == id { payerID = nil }
    var items = items
    for index in items.indices {
      items[index].participantIDs.remove(id)
    }
    self.items = items
  }

  public mutating func recordRequest(
    for participantID: ReceiptParticipant.ID, at date: Date = Date()
  ) {
    guard let index = participants.firstIndex(where: { $0.id == participantID }) else { return }
    participants[index].lastRequestedAt = date
  }

  /// Records that the person using the app opened a payment to `participantID`.
  public mutating func recordPayment(
    to participantID: ReceiptParticipant.ID, at date: Date = Date()
  ) {
    guard let index = participants.firstIndex(where: { $0.id == participantID }) else { return }
    participants[index].lastPaidAt = date
  }

  /// Makes `owner` the person using the app on this receipt, or restores the default name.
  public mutating func setOwner(_ owner: ReceiptOwner?) {
    guard let index = participants.firstIndex(where: { $0.source.isCurrentUser }) else { return }
    participants[index].source = .currentUser(contactIdentifier: owner?.contactIdentifier)
    participants[index].displayName =
      owner?.displayName ?? ReceiptParticipant.defaultCurrentUserName
  }
}
