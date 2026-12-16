import Foundation
import ReceiptKit

public nonisolated struct ReceiptScan: Identifiable, Sendable {
  public enum Source: String, Codable, Sendable {
    case documentCamera
    case photoLibrary
    case manual
  }

  public let id: UUID
  public let pages: [ReceiptPage]
  public let capturedAt: Date
  public let source: Source

  public init(
    id: UUID = UUID(),
    pages: [ReceiptPage],
    capturedAt: Date = Date(),
    source: Source = .documentCamera
  ) {
    self.id = id
    self.pages = pages
    self.capturedAt = capturedAt
    self.source = source
  }
}

nonisolated extension ReceiptScan {
  /// The scan stored with `document`, with its `pages` loaded.
  public init(document: ReceiptDocument, pages: [ReceiptPage]) {
    self.init(
      id: document.id, pages: pages, capturedAt: document.scan.capturedAt,
      source: document.scan.source)
  }
}
