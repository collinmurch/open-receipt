import ReceiptKit
import XCTest

@testable import open_receipt

@MainActor
final class ReceiptDocumentTests: XCTestCase {
  func testDraftRoundTripPreservesReceiptValues() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.merchantName, "Cafe")
    XCTAssertEqual(loadedDraft.total, 11)
    XCTAssertEqual(loadedDraft.items.first?.description, "Coffee")
  }

  func testDraftRoundTripPreservesParticipantsAndAssignments() throws {
    let draft = makeDraft()
    let participant = draft.addManualParticipant(named: "Sam")
    draft.items[0].participantIDs.insert(participant.id)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.participants.map(\.displayName), ["Me", "Sam"])
    XCTAssertEqual(loadedDraft.items[0].participantIDs, [participant.id])
  }

  func testDraftRoundTripPreservesOwner() throws {
    let draft = makeDraft()
    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.currentUser?.source, .currentUser(contactIdentifier: "me"))
    XCTAssertEqual(loadedDraft.currentUser?.displayName, "Alex")
  }

  func testDraftRoundTripPreservesGlobalPersonIdentifier() throws {
    let draft = makeDraft()
    let person = Person.fixture(name: "Sam")
    let participant = draft.addPerson(person)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.participant(forPersonID: person.id)?.id, participant.id)
  }

  func testDraftRoundTripPreservesAdjustmentMethod() throws {
    let draft = makeDraft()
    draft.adjustmentSplitMethod = .even
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.adjustmentSplitMethod, .even)
  }

  func testDraftRoundTripPreservesAdjustmentOrder() throws {
    let draft = makeDraft()
    draft.setAdjustmentOrder([.savings, .tax, .tip])
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.adjustmentOrder, [.savings, .tax, .tip])
  }

  func testDraftRoundTripPreservesSplitParts() throws {
    let draft = makeDraft()
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(
      document: decoder.decode(ReceiptDocument.self, from: encoder.encode(document)))

    XCTAssertEqual(loadedDraft.splitParts(of: ids[0]).map(\.id), ids)
    loadedDraft.recombineItem(id: ids[0])
    XCTAssertEqual(loadedDraft.items.map(\.description), ["Coffee"])
  }

  func testItemWithoutSplitOriginDecodesWithNone() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let object = try JSONSerialization.jsonObject(with: encoder.encode(document.receipt?.items[0]))

    XCTAssertNil((object as? [String: Any])?["splitFrom"])
    XCTAssertNil(document.receipt?.items[0].splitFrom)
  }

  func testSplitWithoutAdjustmentOrderDecodesWithNone() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let data = try encoder.encode(document)
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var split = try XCTUnwrap(json["split"] as? [String: Any])
    split.removeValue(forKey: "adjustmentOrder")
    json["split"] = split

    let legacyData = try JSONSerialization.data(withJSONObject: json)
    let decoded = try decoder.decode(ReceiptDocument.self, from: legacyData)

    XCTAssertNil(decoded.split?.adjustmentOrder)
  }

  func testDraftRoundTripPreservesCompletion() throws {
    let draft = makeDraft()
    draft.complete()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertTrue(loadedDraft.isCompleted)
  }

  func testDraftRoundTripPreservesLastRequestedDate() throws {
    let draft = makeDraft()
    let participant = draft.addManualParticipant(named: "Sam")
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    draft.recordRequest(for: participant.id, at: date)

    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(
      loadedDraft.participants.first { $0.id == participant.id }?.lastRequestedAt,
      date)
  }

  func testParticipantWithoutLastRequestedDateDecodesWithNoDate() throws {
    let draft = makeDraft()
    draft.addManualParticipant(named: "Sam")
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let data = try encoder.encode(document)
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var split = try XCTUnwrap(json["split"] as? [String: Any])
    var participants = try XCTUnwrap(split["participants"] as? [[String: Any]])
    participants[1].removeValue(forKey: "lastRequestedAt")
    split["participants"] = participants
    json["split"] = split

    let legacyData = try JSONSerialization.data(withJSONObject: json)
    let decoded = try decoder.decode(ReceiptDocument.self, from: legacyData)

    XCTAssertNil(decoded.split?.participants[1].lastRequestedAt)
  }

  func testSavingsIsStoredAsSignedAdjustment() throws {
    let draft = makeDraft()
    draft.savings = 2

    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let savings = try XCTUnwrap(
      document.receipt?.amounts.adjustments.first { $0.kind == .savings })

    XCTAssertEqual(savings.amount.value, "-2")
  }

  func testDraftRoundTripPreservesSavings() throws {
    let draft = makeDraft()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.savings, 1)
  }

  func testDraftRoundTripPreservesNegativeSavings() throws {
    let draft = makeDraft()
    draft.savings = -2
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.savings, -2)
  }

  func testDraftRoundTripPreservesTipPercentage() throws {
    let draft = makeDraft()
    draft.setTipPercentage(20)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertEqual(loadedDraft.tipPercentage, 20)
    XCTAssertEqual(loadedDraft.tip, draft.tip)
  }

  func testDraftRoundTripKeepsEnteredTipAnAmount() throws {
    let draft = makeDraft()
    draft.tip = 2
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertNil(loadedDraft.tipPercentage)
  }

  func testDraftRoundTripPreservesSavingsPercentage() throws {
    let draft = makeDraft()
    draft.savingsPercentage = 10
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertTrue(loadedDraft.isSavingsPercentage)
    XCTAssertEqual(loadedDraft.savingsPercentage, 10)
  }

  func testDraftRoundTripKeepsEnteredSavingsAnAmount() throws {
    let draft = makeDraft()
    draft.addAdjustment(.savings, amount: 1)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loadedDraft = try ReceiptDraft(document: document)

    XCTAssertFalse(loadedDraft.isSavingsPercentage)
  }

  func testSplitWithoutTipPercentageDecodesWithNone() throws {
    let draft = makeDraft()
    draft.setTipPercentage(20)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let data = try encoder.encode(document)
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var split = try XCTUnwrap(json["split"] as? [String: Any])
    split.removeValue(forKey: "tipPercentage")
    json["split"] = split

    let legacyData = try JSONSerialization.data(withJSONObject: json)
    let decoded = try decoder.decode(ReceiptDocument.self, from: legacyData)

    XCTAssertNil(decoded.split?.tipPercentage)
  }

  func testLegacyTipMatchingOneSuggestionFollowsIt() throws {
    let loaded = try ReceiptDraft(document: legacyDocument(itemTotal: 10, tip: 2))

    XCTAssertEqual(loaded.tipPercentage, 20)
  }

  func testLegacyTipMatchingSeveralSuggestionsStaysAnAmount() throws {
    let loaded = try ReceiptDraft(document: legacyDocument(itemTotal: 0.05, tip: 0.01))

    XCTAssertNil(loaded.tipPercentage)
  }

  func testLegacyTipMatchingNoSuggestionStaysAnAmount() throws {
    let loaded = try ReceiptDraft(document: legacyDocument(itemTotal: 10, tip: 2.50))

    XCTAssertNil(loaded.tipPercentage)
  }

  func testEnteredTipMatchingSuggestionStaysAnAmount() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], tip: 2)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loaded = try ReceiptDraft(document: document)

    XCTAssertNil(loaded.tipPercentage)
  }

  /// A receipt saved before tips followed a percentage.
  private func legacyDocument(itemTotal: Money, tip: Money) -> ReceiptDocument {
    let draft = ReceiptDraft.fixture(items: ["Coffee": itemTotal], tip: tip)
    var document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    document.split?.tipPercentage = nil
    return document
  }

  func testDecimalStringEncodesAsJSONString() throws {
    let data = try JSONEncoder().encode(DecimalString(7.23 as Money))

    XCTAssertEqual(String(data: data, encoding: .utf8), "\"7.23\"")
  }

  func testDecimalStringWritesAmountAsWritten() {
    XCTAssertEqual(DecimalString(12.5 as Money).value, "12.5")
    XCTAssertEqual(DecimalString(-0.0000325 as Money).value, "-0.0000325")
    XCTAssertEqual(DecimalString(Money.zero).value, "0")
  }

  func testDecimalStringReadsAmountDigitForDigit() throws {
    let data = Data("\"0.30000000000000004\"".utf8)

    let decimal = try JSONDecoder().decode(DecimalString.self, from: data)

    XCTAssertEqual(try decimal.requiredMoney(), Money("0.30000000000000004"))
  }

  func testDecimalStringMatchesSchemaPatternForAmounts() throws {
    for amount: Money in [12.34, -0.0000325, 0, 1e20] {
      XCTAssertTrue(try matchesSchemaDecimalPattern(DecimalString(amount).value), "\(amount)")
    }
  }

  func testDecimalStringWritesSmallQuantityWithoutExponent() {
    XCTAssertEqual(DecimalString(0.00001 as Double).value, "0.00001")
  }

  func testDecimalStringWritesLargeQuantityWithoutExponent() {
    XCTAssertEqual(DecimalString(1e16 as Double).value, "10000000000000000")
  }

  func testDecimalStringWritesNegativeSmallQuantityWithoutExponent() {
    XCTAssertEqual(DecimalString(-3.25e-5 as Double).value, "-0.0000325")
  }

  func testDecimalStringWritesLargeFractionalQuantityWithoutExponent() {
    XCTAssertEqual(DecimalString(1.5e17 as Double).value, "150000000000000000")
  }

  func testDecimalStringKeepsWholeQuantityDecimalPoint() {
    XCTAssertEqual(DecimalString(-2 as Double).value, "-2.0")
  }

  func testDecimalStringRoundTripsSplitQuantity() throws {
    let quantity: Double = 0.0001 / 7

    XCTAssertEqual(try DecimalString(quantity).requiredDouble(), quantity)
  }

  func testDecimalStringRoundTripsSmallestQuantity() throws {
    XCTAssertEqual(
      try DecimalString(.leastNonzeroMagnitude).requiredDouble(), .leastNonzeroMagnitude)
  }

  func testDecimalStringRoundTripsLargestQuantity() throws {
    XCTAssertEqual(
      try DecimalString(.greatestFiniteMagnitude).requiredDouble(), .greatestFiniteMagnitude)
  }

  func testDecimalStringMatchesSchemaPatternForSplitQuantity() throws {
    let quantity: Double = 0.0001 / 7

    XCTAssertTrue(try matchesSchemaDecimalPattern(DecimalString(quantity).value))
  }

  func testDecimalStringMatchesSchemaPatternForLargeQuantity() throws {
    XCTAssertTrue(try matchesSchemaDecimalPattern(DecimalString(1e16 as Double).value))
  }

  func testDecimalStringMatchesSchemaPatternForSmallestQuantity() throws {
    XCTAssertTrue(try matchesSchemaDecimalPattern(DecimalString(-.leastNonzeroMagnitude).value))
  }

  func testDecimalStringReadsExponentForm() throws {
    let data = Data("\"1e-05\"".utf8)

    let decimal = try JSONDecoder().decode(DecimalString.self, from: data)

    XCTAssertEqual(try decimal.requiredDouble(), 0.00001)
    XCTAssertEqual(try decimal.requiredMoney(), 0.00001)
  }

  func testDecimalStringRejectsNonFiniteValue() {
    let data = Data("\"nan\"".utf8)

    XCTAssertThrowsError(try JSONDecoder().decode(DecimalString.self, from: data))
  }

  func testDecimalStringRejectsNonFiniteEncoding() {
    XCTAssertThrowsError(try JSONEncoder().encode(DecimalString(.infinity)))
  }

  func testNeedsRescanWhenPagesWereNotRecognized() {
    var document = ReceiptDocument.pending(id: UUID())
    document.scan.pages = [makePage()]

    XCTAssertTrue(document.needsRescan)
  }

  func testNeedsRescanAfterPageIsAdded() {
    var document = ReceiptDocument.pending(id: UUID())
    let recognized = makePage()
    document.scan.pages = [recognized, makePage()]
    document.recognition.pageIDs = [recognized.id]

    XCTAssertTrue(document.needsRescan)
  }

  func testDoesNotNeedRescanWhenPagesWereRecognized() {
    var document = ReceiptDocument.pending(id: UUID())
    let page = makePage()
    document.scan.pages = [page]
    document.recognition.pageIDs = [page.id]

    XCTAssertFalse(document.needsRescan)
  }

  func testReorderedPagesDoNotNeedRescan() {
    var document = ReceiptDocument.pending(id: UUID())
    let pages = [makePage(), makePage()]
    document.scan.pages = pages.reversed()
    document.recognition.pageIDs = pages.map(\.id)

    XCTAssertFalse(document.needsRescan)
  }

  func testReceiptWithoutPagesDoesNotNeedRescan() {
    XCTAssertFalse(ReceiptDocument.pending(id: UUID()).needsRescan)
  }

  func testRecognizedPagesEncodeAsPageIds() throws {
    var document = ReceiptDocument.pending(id: UUID())
    document.recognition.pageIDs = [UUID()]

    let object = try JSONSerialization.jsonObject(with: encoder.encode(document.recognition))

    XCTAssertNotNil((object as? [String: Any])?["pageIds"])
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
    let pattern = try XCTUnwrap(decimal?["pattern"] as? String)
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
