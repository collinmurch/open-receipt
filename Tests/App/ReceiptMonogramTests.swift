import Testing

@testable import open_receipt

struct ReceiptMonogramTests {
  @Test func initialsUseFirstTwoWords() {
    #expect(ReceiptMonogram.initials(for: "Juniper Market") == "JM")
  }

  @Test func initialsUseSingleWord() {
    #expect(ReceiptMonogram.initials(for: "starbucks") == "S")
  }

  @Test func initialsSkipPunctuation() {
    #expect(ReceiptMonogram.initials(for: "Trader Joe's #552") == "TJ")
  }

  @Test func initialsSplitOnHyphen() {
    #expect(ReceiptMonogram.initials(for: "Chick-fil-A") == "CF")
  }

  @Test func initialsReturnNilForBlankName() {
    #expect(ReceiptMonogram.initials(for: "  ") == nil)
  }
}
