import SwiftUI

/// The ways to start a receipt, as a pane beside the library on a display wide enough for both.
/// It's the chooser the new receipt button raises elsewhere, always showing.
struct NewReceiptPane: View {
  private static let sources: [NewReceiptSource] = [.scan, .importPhotos, .create]

  let transitionNamespace: Namespace.ID
  let onChoose: (NewReceiptSource) -> Void
  @State private var chosenCount = 0

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        // Styled and placed like the library's section headers beside it.
        Text("New Receipt")
          .font(.title3.weight(.bold))
          .padding(.horizontal, 8)
          .padding(.bottom, 4)
          .accessibilityAddTraits(.isHeader)
        GlassEffectContainer(spacing: 12) {
          VStack(spacing: 12) {
            ForEach(Self.sources, id: \.self) { source in
              let button = NewReceiptSourceButton(source: source) { choose(source) }
              if source == .create {
                // Create opens an empty receipt, which zooms out of its button.
                button.matchedTransitionSource(
                  id: HomeZoomSource.newReceipt, in: transitionNamespace)
              } else {
                button
              }
            }
          }
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 10)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .sensoryFeedback(.selection, trigger: chosenCount)
  }

  private func choose(_ source: NewReceiptSource) {
    chosenCount += 1
    onChoose(source)
  }
}
