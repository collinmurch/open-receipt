import Foundation
import Testing

@testable import open_receipt

struct SampleReceiptsTests {
  @Test func sampleReceiptsStartOnInDevelopment() {
    #expect(SampleReceipts.isEnabled(in: .development, defaults: .isolated()))
  }

  @Test func sampleReceiptsStartOffInTestFlight() {
    #expect(!SampleReceipts.isEnabled(in: .testFlight, defaults: .isolated()))
  }

  @Test func sampleReceiptsFollowSettingInTestFlight() {
    let defaults = UserDefaults.isolated()
    defaults.set(true, forKey: SampleReceipts.key)

    #expect(SampleReceipts.isEnabled(in: .testFlight, defaults: defaults))
  }

  @Test func sampleReceiptsNeverApplyInAppStore() {
    let defaults = UserDefaults.isolated()
    defaults.set(true, forKey: SampleReceipts.key)

    #expect(!SampleReceipts.isEnabled(in: .appStore, defaults: defaults))
  }
}
