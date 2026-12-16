import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptFlowSavingTests: ReceiptFlowTesting {
  @Test func autosaveWritesChangedDraft() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)
    let editor = try #require(model.editor)

    editor.draft.merchantName = "Updated"
    await model.autosave()

    let saved = await recorder.values
    #expect(saved.last?.receipt?.merchant.name == "Updated")
  }

  @Test func flushWritesWithoutDebounce() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)
    let editor = try #require(model.editor)
    editor.draft.setTotal(12)

    let didSave = await model.flush()

    #expect(didSave)
    let saved = await recorder.values
    #expect(saved.last?.receipt?.amounts.total.value == "12")
  }

  @Test func saveKeepsReviewingSameReceipt() async throws {
    let model = await reviewingModel(merchantName: "Saved")
    let editor = try #require(model.editor)
    editor.draft.merchantName = "Updated"

    _ = await model.flush()

    #expect(model.editor === editor)
    #expect(model.document?.receipt?.merchant.name == "Updated")
  }

  @Test func flushWithoutChangesDoesNotSave() async {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)

    _ = await model.flush()

    let saved = await recorder.values
    #expect(saved.isEmpty)
  }

  @Test func flushAfterOnlyStartingToTypeDoesNotSave() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let model = await reviewingModel(merchantName: "Saved", recorder: recorder)
    let editor = try #require(model.editor)
    editor.draft.beginEditing(.total)

    _ = await model.flush()

    let saved = await recorder.values
    #expect(saved.isEmpty)
  }
}
