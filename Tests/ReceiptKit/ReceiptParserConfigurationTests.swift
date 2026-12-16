import Testing

@testable import ReceiptKit

struct ReceiptParserConfigurationTests {
  @Test func standardConfigurationHasNoVariant() {
    #expect(ReceiptParserConfiguration.standard.variantDescription == nil)
  }

  @Test func configurationDescribesChangedReasoning() {
    let configuration = ReceiptParserConfiguration(reasoningLevel: .light)

    #expect(configuration.variantDescription == "reasoning=light")
  }

  @Test func configurationDescribesPixelLimit() {
    let configuration = ReceiptParserConfiguration(maxPixelDimension: 2048)

    #expect(configuration.variantDescription == "max-pixels=2048")
  }
}
