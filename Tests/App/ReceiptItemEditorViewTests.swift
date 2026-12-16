import Testing

@testable import open_receipt

struct ReceiptItemEditorViewTests {
  @Test func returnAtEndOfNameIsRemoved() {
    #expect(ReceiptItemEditorView.singleLine("Oat Milk\n") == "Oat Milk")
  }

  @Test func lineBreaksInPastedNameBecomeSpaces() {
    #expect(ReceiptItemEditorView.singleLine("Oat\nMilk\r\n2%") == "Oat Milk 2%")
  }
}
