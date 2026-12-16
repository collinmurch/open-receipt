import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptDocumentTests {
  @Test func draftRoundTripPreservesReceiptValues() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.merchantName == "Cafe")
    #expect(loadedDraft.total == 11)
    #expect(loadedDraft.items.first?.description == "Coffee")
  }

  @Test func draftRoundTripPreservesParticipantsAndAssignments() throws {
    var draft = makeDraft()
    let participant = draft.addManualParticipant(named: "Sam")
    draft.items[0].participantIDs.insert(participant.id)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.participants.map(\.displayName) == ["Me", "Sam"])
    #expect(loadedDraft.items[0].participantIDs == [participant.id])
  }

  @Test func draftRoundTripPreservesOwner() throws {
    var draft = makeDraft()
    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.currentUser?.source == .currentUser(contactIdentifier: "me"))
    #expect(loadedDraft.currentUser?.displayName == "Alex")
  }

  @Test func draftRoundTripPreservesGlobalPersonIdentifier() throws {
    var draft = makeDraft()
    let person = Person.fixture(name: "Sam")
    let participant = draft.addPerson(person)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.participant(forPersonID: person.id)?.id == participant.id)
  }

  @Test func draftRoundTripPreservesAdjustmentMethod() throws {
    var draft = makeDraft()
    draft.adjustmentSplitMethod = .even
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.adjustmentSplitMethod == .even)
  }

  @Test func draftRoundTripPreservesAdjustmentOrder() throws {
    var draft = makeDraft()
    draft.setAdjustmentOrder([.savings, .tax, .tip])
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.adjustmentOrder == [.savings, .tax, .tip])
  }

  @Test func draftRoundTripPreservesSplitParts() throws {
    var draft = makeDraft()
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    var loadedDraft = try ReceiptDraft(
      document: decoder.decode(ReceiptDocument.self, from: encoder.encode(document)))

    #expect(loadedDraft.splitParts(of: ids[0]).map(\.id) == ids)
    loadedDraft.recombineItem(id: ids[0])
    #expect(loadedDraft.items.map(\.description) == ["Coffee"])
  }

  @Test func itemWithoutSplitOriginDecodesWithNone() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let object = try JSONSerialization.jsonObject(with: encoder.encode(document.receipt?.items[0]))

    #expect((object as? [String: Any])?["splitFrom"] == nil)
    #expect(document.receipt?.items[0].splitFrom == nil)
  }

  @Test func splitWithoutAdjustmentOrderDecodesWithNone() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let data = try encoder.encode(document)
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var split = try #require(json["split"] as? [String: Any])
    split.removeValue(forKey: "adjustmentOrder")
    json["split"] = split

    let legacyData = try JSONSerialization.data(withJSONObject: json)
    let decoded = try decoder.decode(ReceiptDocument.self, from: legacyData)

    #expect(decoded.split?.adjustmentOrder == nil)
  }

  @Test func draftRoundTripPreservesCompletion() throws {
    var draft = makeDraft()
    draft.complete()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.isCompleted)
  }

  @Test func draftRoundTripPreservesLastRequestedDate() throws {
    var draft = makeDraft()
    let participant = draft.addManualParticipant(named: "Sam")
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    draft.recordRequest(for: participant.id, at: date)

    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.participants.first { $0.id == participant.id }?.lastRequestedAt == date)
  }

  @Test func participantWithoutLastRequestedDateDecodesWithNoDate() throws {
    var draft = makeDraft()
    draft.addManualParticipant(named: "Sam")
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let data = try encoder.encode(document)
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var split = try #require(json["split"] as? [String: Any])
    var participants = try #require(split["participants"] as? [[String: Any]])
    participants[1].removeValue(forKey: "lastRequestedAt")
    split["participants"] = participants
    json["split"] = split

    let legacyData = try JSONSerialization.data(withJSONObject: json)
    let decoded = try decoder.decode(ReceiptDocument.self, from: legacyData)

    #expect(decoded.split?.participants[1].lastRequestedAt == nil)
  }

  @Test func savingsIsStoredAsSignedAdjustment() throws {
    var draft = makeDraft()
    draft.savings = 2

    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let savings = try #require(document.receipt?.amounts.adjustments.first { $0.kind == .savings })

    #expect(savings.amount.value == "-2")
  }

  @Test func draftRoundTripPreservesSavings() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.savings == 1)
  }

  @Test func draftRoundTripPreservesNegativeSavings() throws {
    var draft = makeDraft()
    draft.savings = -2
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.savings == -2)
  }

  @Test func draftRoundTripPreservesTipPercentage() throws {
    var draft = makeDraft()
    draft.setTipPercentage(20)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.tipPercentage == 20)
    #expect(loadedDraft.tip == draft.tip)
  }

  @Test func draftRoundTripKeepsEnteredTipAnAmount() throws {
    var draft = makeDraft()
    draft.tip = 2
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.tipPercentage == nil)
  }

  @Test func draftRoundTripPreservesSavingsPercentage() throws {
    var draft = makeDraft()
    draft.savingsPercentage = 10
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(loadedDraft.isSavingsPercentage)
    #expect(loadedDraft.savingsPercentage == 10)
  }

  @Test func draftRoundTripKeepsEnteredSavingsAnAmount() throws {
    var draft = makeDraft()
    draft.addAdjustment(.savings, amount: 1)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    #expect(!loadedDraft.isSavingsPercentage)
  }

  @Test func splitWithoutTipPercentageDecodesWithNone() throws {
    var draft = makeDraft()
    draft.setTipPercentage(20)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let data = try encoder.encode(document)
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var split = try #require(json["split"] as? [String: Any])
    split.removeValue(forKey: "tipPercentage")
    json["split"] = split

    let legacyData = try JSONSerialization.data(withJSONObject: json)
    let decoded = try decoder.decode(ReceiptDocument.self, from: legacyData)

    #expect(decoded.split?.tipPercentage == nil)
  }

  @Test func legacyTipMatchingOneSuggestionFollowsIt() throws {
    let loaded = try ReceiptDraft(document: legacyDocument(itemTotal: 10, tip: 2))

    #expect(loaded.tipPercentage == 20)
  }

  @Test func legacyTipMatchingSeveralSuggestionsStaysAnAmount() throws {
    let loaded = try ReceiptDraft(document: legacyDocument(itemTotal: 0.05, tip: 0.01))

    #expect(loaded.tipPercentage == nil)
  }

  @Test func legacyTipMatchingNoSuggestionStaysAnAmount() throws {
    let loaded = try ReceiptDraft(document: legacyDocument(itemTotal: 10, tip: 2.50))

    #expect(loaded.tipPercentage == nil)
  }

  @Test func enteredTipMatchingSuggestionStaysAnAmount() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], tip: 2)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loaded = try ReceiptDraft(document: document)

    #expect(loaded.tipPercentage == nil)
  }

  /// A receipt saved before tips followed a percentage.
  private func legacyDocument(itemTotal: Money, tip: Money) -> ReceiptDocument {
    let draft = ReceiptDraft.fixture(items: ["Coffee": itemTotal], tip: tip)
    var document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    document.split?.tipPercentage = nil
    return document
  }

  @Test func decimalStringEncodesAsJSONString() throws {
    let data = try JSONEncoder().encode(DecimalString(7.23 as Money))

    #expect(String(data: data, encoding: .utf8) == "\"7.23\"")
  }

  @Test func decimalStringWritesAmountAsWritten() {
    #expect(DecimalString(12.5 as Money).value == "12.5")
    #expect(DecimalString(-0.0000325 as Money).value == "-0.0000325")
    #expect(DecimalString(Money.zero).value == "0")
  }

  @Test func decimalStringReadsAmountDigitForDigit() throws {
    let data = Data("\"0.30000000000000004\"".utf8)

    let decimal = try JSONDecoder().decode(DecimalString.self, from: data)

    #expect(try decimal.requiredMoney() == Money("0.30000000000000004"))
  }

  @Test(arguments: [12.34, -0.0000325, 0, 1e20] as [Money])
  func decimalStringMatchesSchemaPatternForAmounts(_ amount: Money) throws {
    #expect(try matchesSchemaDecimalPattern(DecimalString(amount).value))
  }

  @Test func decimalStringWritesSmallQuantityWithoutExponent() {
    #expect(DecimalString(0.00001 as Double).value == "0.00001")
  }

  @Test func decimalStringWritesLargeQuantityWithoutExponent() {
    #expect(DecimalString(1e16 as Double).value == "10000000000000000")
  }

  @Test func decimalStringWritesNegativeSmallQuantityWithoutExponent() {
    #expect(DecimalString(-3.25e-5 as Double).value == "-0.0000325")
  }

  @Test func decimalStringWritesLargeFractionalQuantityWithoutExponent() {
    #expect(DecimalString(1.5e17 as Double).value == "150000000000000000")
  }

  @Test func decimalStringKeepsWholeQuantityDecimalPoint() {
    #expect(DecimalString(-2 as Double).value == "-2.0")
  }

  @Test func decimalStringRoundTripsSplitQuantity() throws {
    let quantity: Double = 0.0001 / 7

    #expect(try DecimalString(quantity).requiredDouble() == quantity)
  }

  @Test func decimalStringRoundTripsSmallestQuantity() throws {
    #expect(try DecimalString(.leastNonzeroMagnitude).requiredDouble() == .leastNonzeroMagnitude)
  }

  @Test func decimalStringRoundTripsLargestQuantity() throws {
    #expect(
      try DecimalString(.greatestFiniteMagnitude).requiredDouble() == .greatestFiniteMagnitude)
  }

  @Test func decimalStringMatchesSchemaPatternForSplitQuantity() throws {
    let quantity: Double = 0.0001 / 7

    #expect(try matchesSchemaDecimalPattern(DecimalString(quantity).value))
  }

  @Test func decimalStringMatchesSchemaPatternForLargeQuantity() throws {
    #expect(try matchesSchemaDecimalPattern(DecimalString(1e16 as Double).value))
  }

  @Test func decimalStringMatchesSchemaPatternForSmallestQuantity() throws {
    #expect(try matchesSchemaDecimalPattern(DecimalString(-.leastNonzeroMagnitude).value))
  }

  @Test func decimalStringReadsExponentForm() throws {
    let data = Data("\"1e-05\"".utf8)

    let decimal = try JSONDecoder().decode(DecimalString.self, from: data)

    #expect(try decimal.requiredDouble() == 0.00001)
    #expect(try decimal.requiredMoney() == 0.00001)
  }

  @Test func decimalStringRejectsNonFiniteValue() {
    let data = Data("\"nan\"".utf8)

    #expect(throws: (any Error).self) { try JSONDecoder().decode(DecimalString.self, from: data) }
  }

  @Test func decimalStringRejectsNonFiniteEncoding() {
    #expect(throws: (any Error).self) { try JSONEncoder().encode(DecimalString(.infinity)) }
  }

  @Test func needsRescanWhenPagesWereNotRecognized() {
    var document = ReceiptDocument.pending(id: UUID())
    document.scan.pages = [makePage()]

    #expect(document.needsRescan)
  }

  @Test func needsRescanAfterPageIsAdded() {
    var document = ReceiptDocument.pending(id: UUID())
    let recognized = makePage()
    document.scan.pages = [recognized, makePage()]
    document.recognition.pageIDs = [recognized.id]

    #expect(document.needsRescan)
  }

  @Test func doesNotNeedRescanWhenPagesWereRecognized() {
    var document = ReceiptDocument.pending(id: UUID())
    let page = makePage()
    document.scan.pages = [page]
    document.recognition.pageIDs = [page.id]

    #expect(!document.needsRescan)
  }

  @Test func reorderedPagesDoNotNeedRescan() {
    var document = ReceiptDocument.pending(id: UUID())
    let pages = [makePage(), makePage()]
    document.scan.pages = pages.reversed()
    document.recognition.pageIDs = pages.map(\.id)

    #expect(!document.needsRescan)
  }

  @Test func receiptWithoutPagesDoesNotNeedRescan() {
    #expect(!ReceiptDocument.pending(id: UUID()).needsRescan)
  }

  @Test func recognizedPagesEncodeAsPageIds() throws {
    var document = ReceiptDocument.pending(id: UUID())
    document.recognition.pageIDs = [UUID()]

    let object = try JSONSerialization.jsonObject(with: encoder.encode(document.recognition))

    #expect((object as? [String: Any])?["pageIds"] != nil)
  }

  /// Whether `value` matches the schema's decimal pattern, read from the schema itself.
  private func matchesSchemaDecimalPattern(_ value: String) throws -> Bool {
    let schemaURL = URL(filePath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Schemas/ReceiptDocument.schema.json")
    let schema = try JSONSerialization.jsonObject(with: Data(contentsOf: schemaURL))
    let decimal = (schema as? [String: Any])
      .flatMap { $0["$defs"] as? [String: Any] }
      .flatMap { $0["decimal"] as? [String: Any] }
    let pattern = try #require(decimal?["pattern"] as? String)
    return try Regex(pattern).firstMatch(in: value) != nil
  }

  private func makePage() -> ReceiptDocument.Page {
    ReceiptDocument.Page(id: UUID(), file: "pages/page.heic", mediaType: "image/heic")
  }

  private func makeDraft() -> ReceiptDraft {
    ReceiptDraft(
      receipt: ParsedReceipt(
        merchantName: "Cafe",
        date: "2026-08-11",
        subtotal: 10,
        tax: 1,
        savings: 1,
        total: 11,
        currency: "USD",
        payment: ReceiptPayment(method: "Card", last4: "4242"),
        items: [ReceiptItem(description: "Coffee", quantity: 2, lineTotal: 10)]),
      backgroundStyle: .mint)
  }

  private var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }

  private var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
