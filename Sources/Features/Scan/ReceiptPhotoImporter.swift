import ImageIO
import PhotosUI
import ReceiptKit
import SwiftUI

nonisolated enum ReceiptPhotoImporter {
  /// Why none of the selected photos became pages.
  static let unreadableDescription =
    "The selected images couldn’t be opened. Select different images."

  /// Reads the selected photos concurrently and returns them in selection order, skipping any
  /// that cannot be decoded.
  static func pages(from items: [PhotosPickerItem]) async -> [ReceiptPage] {
    let loaded = await withTaskGroup(of: (Int, ReceiptPage?).self) { group in
      for (index, item) in items.enumerated() {
        group.addTask {
          guard let data = try? await item.loadTransferable(type: Data.self) else {
            return (index, nil)
          }
          return (index, ReceiptPhotoImporter.page(from: data))
        }
      }
      var pages: [(index: Int, page: ReceiptPage)] = []
      for await (index, page) in group {
        if let page { pages.append((index, page)) }
      }
      return pages
    }
    return loaded.sorted { $0.index < $1.index }.map(\.page)
  }

  /// Decodes an upright page no larger than `maximumPixelDimension` on its longest side. Photos
  /// are decoded straight to the size the model reads, which keeps a 48-megapixel photo from
  /// being expanded to full resolution in memory.
  static func page(
    from data: Data,
    maximumPixelDimension: Int = ReceiptPage.maximumPixelDimension
  ) -> ReceiptPage? {
    let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
      return nil
    }
    let thumbnailOptions =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maximumPixelDimension,
      ] as CFDictionary
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
      return nil
    }
    return ReceiptPage(image: image)
  }
}

extension View {
  /// Presents the photo library to pick up to eight photos of a receipt, in the order they're
  /// picked, and hands `onPick` a way to read them into pages.
  func receiptPhotoPicker(
    isPresented: Binding<Bool>,
    onPick: @escaping (_ pages: @escaping @Sendable () async -> [ReceiptPage]) -> Void
  ) -> some View {
    modifier(ReceiptPhotoPicker(isPresented: isPresented, onPick: onPick))
  }
}

private struct ReceiptPhotoPicker: ViewModifier {
  @Binding var isPresented: Bool
  let onPick: (_ pages: @escaping @Sendable () async -> [ReceiptPage]) -> Void
  @State private var items: [PhotosPickerItem] = []

  func body(content: Content) -> some View {
    content
      .photosPicker(
        isPresented: simulatedPhoto == nil ? $isPresented : .constant(false),
        selection: $items,
        maxSelectionCount: 8,
        selectionBehavior: .ordered,
        matching: .images
      )
      .onChange(of: items) { _, items in
        guard !items.isEmpty else { return }
        self.items = []
        onPick { await ReceiptPhotoImporter.pages(from: items) }
      }
      .onChange(of: isPresented) { _, isPresented in
        guard isPresented, let simulatedPhoto else { return }
        self.isPresented = false
        onPick {
          guard let data = try? Data(contentsOf: simulatedPhoto) else { return [] }
          return ReceiptPhotoImporter.page(from: data).map { [$0] } ?? []
        }
      }
  }

  /// The photo `make sim` picks in place of the photo library, whose picker runs outside the app
  /// where AXe can't find its photos by label. It's set with `-SimulatedPhotoImport <path>`.
  private var simulatedPhoto: URL? {
    #if DEBUG
      UserDefaults.standard.string(forKey: "SimulatedPhotoImport").map { URL(filePath: $0) }
    #else
      nil
    #endif
  }
}
