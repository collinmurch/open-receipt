import Foundation
import Testing

@testable import SplitKit

struct ReceiptBackgroundStyleTests {
  @Test func randomStyleUsesTwoDistinctColors() {
    for _ in 0..<100 {
      let style = ReceiptBackgroundStyle.random()

      #expect(style.primary != style.secondary)
    }
  }

  @Test func colorPairRoundTrips() throws {
    let style = ReceiptBackgroundStyle(primary: .amber, secondary: .indigo)

    let data = try JSONEncoder().encode(style)
    let decoded = try JSONDecoder().decode(ReceiptBackgroundStyle.self, from: data)

    #expect(decoded == style)
  }
}
