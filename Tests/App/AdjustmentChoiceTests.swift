import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

struct AdjustmentChoiceTests {
  private let presets = [
    AdjustmentPreset(title: "18%", amount: 1.80, percentage: 18),
    AdjustmentPreset(title: "20%", amount: 2, percentage: 20),
  ]

  @Test func percentagePresetRoundsToCurrency() {
    let preset = AdjustmentPreset.percentage(18, of: 42.10, currencyCode: "USD")

    #expect(preset.amount == 7.58)
  }

  @Test func percentagePresetRoundsToWholeYen() {
    let preset = AdjustmentPreset.percentage(18, of: 1015, currencyCode: "JPY")

    #expect(preset.amount == 183)
  }

  @Test func percentagePresetIsTitledWithPercentage() {
    let preset = AdjustmentPreset.percentage(18, of: 10, currencyCode: "USD")

    #expect(preset.title == 18.0.formatted(.percent.scale(1)))
  }

  @Test func middlePresetOfThreeIsSecond() {
    let presets = presets + [AdjustmentPreset(title: "22%", amount: 2.20)]

    #expect(presets.middle?.title == "20%")
  }

  @Test func noMiddlePresetWhenEmpty() {
    #expect([AdjustmentPreset]().middle == nil)
  }

  @Test func percentageChoosesItsPreset() {
    let choice = AdjustmentChoice(percentage: 20, presets: presets)

    #expect(choice == .preset(presets[1]))
  }

  @Test func percentageChoosesItsPresetAmongPresetsOfOneAmount() {
    let presets = [18, 20, 22].map {
      AdjustmentPreset.percentage($0, of: 0.05, currencyCode: "USD")
    }

    let choice = AdjustmentChoice(percentage: 22, presets: presets)

    #expect(choice.percentage == 22)
  }

  @Test func noPercentageIsCustom() {
    #expect(AdjustmentChoice(percentage: nil, presets: presets) == .custom)
  }

  @Test func percentageWithoutPresetIsCustom() {
    #expect(AdjustmentChoice(percentage: 25, presets: presets) == .custom)
  }

  @Test func customHasNoPercentage() {
    #expect(AdjustmentChoice.custom.percentage == nil)
  }

  @Test func presetWithoutPercentageHasNone() {
    let choice = AdjustmentChoice.preset(AdjustmentPreset(title: "Auto", amount: 1))

    #expect(choice.percentage == nil)
  }
}
