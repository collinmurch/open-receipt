import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptBalanceNoticeTests {
  @Test func receiptThatAddsUpHasNoNotices() {
    let draft = ReceiptDraft.fixture(tax: 3)

    #expect(ReceiptBalanceNotice.notice(for: draft) == nil)
  }

  @Test func itemsShortOfSubtotal() throws {
    let draft = ReceiptDraft.fixture(subtotal: 35, tax: 3)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.kind == .items)
    #expect(notice.title == "Items are $5.00 short")
    #expect(
      notice.message
        == "The items come to $30.00, but the receipt’s subtotal is $35.00. An item may be missing or misread."
    )
    #expect(notice.field == .subtotal)
  }

  @Test func itemsShortOfferAddingTheDifference() throws {
    let draft = ReceiptDraft.fixture(subtotal: 35, tax: 3)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.actions == [.addItem(5), .setSubtotal(30)])
  }

  @Test func itemsOverOnlyOfferSettingSubtotal() throws {
    let draft = ReceiptDraft.fixture(subtotal: 25, tax: 3)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.title == "Items are $5.00 over")
    #expect(notice.actions == [.setSubtotal(30)])
  }

  @Test func misreadSubtotalIsOneNotice() throws {
    let draft = ReceiptDraft.fixture(subtotal: 80, tax: 3, total: 33)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.kind == .subtotal)
    #expect(notice.actions == [.setSubtotal(30)])
  }

  @Test func totalHigherThanItsParts() throws {
    let draft = ReceiptDraft.fixture(tax: 3, total: 34.50)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.kind == .total)
    #expect(notice.title == "Total is $1.50 higher")
    #expect(notice.actions == [.setTotal(33)])
    #expect(notice.field == .total)
  }

  @Test func totalLowerThanItsParts() throws {
    let draft = ReceiptDraft.fixture(tax: 3, total: 32)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.title == "Total is $1.00 lower")
  }

  @Test func totalNoticeNamesEachPart() throws {
    var draft = ReceiptDraft.fixture(tax: 3, total: 40)
    draft.tip = 6

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.message.hasPrefix("The subtotal, tax, and tip come to $39.00"))
  }

  @Test func totalNoticeWithoutSubtotalNamesItems() throws {
    let draft = ReceiptDraft.fixture(subtotal: 0, total: 31)

    let notice = try #require(ReceiptBalanceNotice.notice(for: draft))

    #expect(notice.message.hasPrefix("The items come to $30.00"))
  }

  @Test func bothStepsOffShowOnlyItems() {
    let draft = ReceiptDraft.fixture(subtotal: 35, tax: 3, total: 40)

    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .items)
  }

  @Test func fixingSubtotalRevealsTotal() {
    var draft = ReceiptDraft.fixture(subtotal: 35, tax: 3, total: 40)

    draft.setSubtotal(30)

    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .total)
  }
}
