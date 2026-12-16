import ReceiptKit
import XCTest

@testable import SplitKit
@testable import open_receipt

@MainActor
final class ReceiptFlowSavingTests: XCTestCase, ReceiptFlowTesting {
  func testAutosaveWritesChangedDraft() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)
    let editor = try XCTUnwrap(model.editor)

    editor.draft.merchantName = "Updated"
    await model.autosave()

    let saved = await recorder.values
    XCTAssertEqual(saved.last?.receipt?.merchant.name, "Updated")
  }

  func testFlushWritesWithoutDebounce() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)
    let editor = try XCTUnwrap(model.editor)
    editor.draft.setTotal(12)

    let didSave = await model.flush()

    XCTAssertTrue(didSave)
    let saved = await recorder.values
    XCTAssertEqual(saved.last?.receipt?.amounts.total.value, "12")
  }

  func testSaveKeepsReviewingSameReceipt() async throws {
    let model = await reviewingModel(merchantName: "Saved")
    let editor = try XCTUnwrap(model.editor)
    editor.draft.merchantName = "Updated"

    _ = await model.flush()

    XCTAssertTrue(model.editor === editor)
    XCTAssertEqual(model.document?.receipt?.merchant.name, "Updated")
  }

  func testFlushWithoutChangesDoesNotSave() async {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)

    _ = await model.flush()

    let saved = await recorder.values
    XCTAssertTrue(saved.isEmpty)
  }

  func testFlushAfterOnlyStartingToTypeDoesNotSave() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)
    let editor = try XCTUnwrap(model.editor)
    editor.draft.beginEditing(.total)

    _ = await model.flush()

    let saved = await recorder.values
    XCTAssertTrue(saved.isEmpty)
  }
}
