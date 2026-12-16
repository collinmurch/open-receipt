import Testing
import UIKit

@testable import open_receipt

@MainActor
struct NewReceiptQuickActionsTests {
  @Test func eachSourceRoundTripsThroughItsType() {
    for source in NewReceiptSource.allCases {
      #expect(NewReceiptSource(quickActionType: source.quickActionType) == source)
    }
  }

  @Test func typesAreDistinct() {
    let types = Set(NewReceiptSource.allCases.map(\.quickActionType))

    #expect(types.count == NewReceiptSource.allCases.count)
  }

  @Test func unknownTypeIsNotASource() {
    #expect(NewReceiptSource(quickActionType: "com.example.unknown") == nil)
  }

  @Test func performQueuesMatchingSource() {
    let quickActions = NewReceiptQuickActions()
    let item = UIApplicationShortcutItem(
      type: NewReceiptSource.importPhotos.quickActionType, localizedTitle: "Import")

    #expect(quickActions.perform(item))
    #expect(quickActions.pending == .importPhotos)
  }

  @Test func performIgnoresUnknownItem() {
    let quickActions = NewReceiptQuickActions()
    let item = UIApplicationShortcutItem(type: "com.example.unknown", localizedTitle: "Unknown")

    #expect(!quickActions.perform(item))
    #expect(quickActions.pending == nil)
  }

  @Test func infoPlistDeclaresEverySource() throws {
    let items = try #require(
      Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: Any]])
    let types = items.compactMap { $0["UIApplicationShortcutItemType"] as? String }

    #expect(types == [NewReceiptSource.scan, .importPhotos, .create].map(\.quickActionType))
  }
}
