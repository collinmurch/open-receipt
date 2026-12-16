import SplitKit
import SwiftUI

/// A receipt's photos beside it while it's edited, on a display wide enough for both, so what was
/// read can be checked against the paper. Each photo zooms, and swiping moves between them.
struct ReceiptPhotosPane: View {
  let receiptID: UUID
  let pages: [ReceiptDocument.Page]
  @State private var images: [ReceiptDocument.Page.ID: UIImage] = [:]
  @Environment(AppServices.self) private var services

  var body: some View {
    TabView {
      ForEach(pages) { page in
        Group {
          if let image = images[page.id] {
            ZoomableImage(image: image, cornerRadius: 18)
          } else {
            ProgressView()
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .tabViewStyle(.page(indexDisplayMode: pages.count > 1 ? .always : .never))
    // Level with the first card of the receipt beside it.
    .padding(.top, 16)
    .task(id: pages.map(\.id)) { await loadImages() }
    .accessibilityLabel("Receipt Photos")
  }

  private func loadImages() async {
    guard let urls = try? await services.receipts.pageURLs(receiptID) else { return }
    let urlsByFilename = Dictionary(
      urls.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
    for page in pages where images[page.id] == nil {
      guard let url = urlsByFilename[URL(filePath: page.file).lastPathComponent] else { continue }
      images[page.id] = await Self.image(at: url)
    }
  }

  @concurrent
  private static func image(at url: URL) async -> UIImage? {
    UIImage(contentsOfFile: url.path(percentEncoded: false))?.preparingForDisplay()
  }
}
