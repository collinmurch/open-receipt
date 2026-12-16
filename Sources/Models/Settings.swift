import Foundation
import ReceiptKit
import SplitKit
import SwiftUI

/// A preference kept in `UserDefaults`: where it's kept, what it starts as, and which stored
/// values count. Views keep one with `@AppStorage(setting)`, and everything else reads `value()`.
nonisolated struct Setting<Value: Sendable>: Sendable {
  let key: String
  let initialValue: Value
  private let stored: @Sendable (UserDefaults) -> Value?

  private init(
    _ key: String, initialValue: Value, stored: @escaping @Sendable (UserDefaults) -> Value?
  ) {
    self.key = key
    self.initialValue = initialValue
    self.stored = stored
  }

  /// The stored value, or `initialValue` when none valid is stored.
  func value(in defaults: UserDefaults = .standard) -> Value {
    stored(defaults) ?? initialValue
  }
}

nonisolated extension Setting where Value: RawRepresentable, Value.RawValue == String {
  init(_ key: String, initially initialValue: Value) {
    self.init(key, initialValue: initialValue) { defaults in
      defaults.string(forKey: key).flatMap(Value.init(rawValue:))
    }
  }
}

nonisolated extension Setting where Value == String {
  init(
    _ key: String, initially initialValue: String,
    where isValid: @escaping @Sendable (String) -> Bool
  ) {
    self.init(key, initialValue: initialValue) { defaults in
      defaults.string(forKey: key).flatMap { isValid($0) ? $0 : nil }
    }
  }
}

nonisolated extension Setting where Value == Int {
  init(_ key: String, initially initialValue: Int, in range: ClosedRange<Int>) {
    self.init(key, initialValue: initialValue) { defaults in
      (defaults.object(forKey: key) as? Int).flatMap { range.contains($0) ? $0 : nil }
    }
  }
}

nonisolated extension Setting where Value == Bool {
  init(_ key: String, initially initialValue: Bool) {
    self.init(key, initialValue: initialValue) { defaults in defaults.object(forKey: key) as? Bool }
  }
}

extension AppStorage {
  init(_ setting: Setting<Value>) where Value: RawRepresentable, Value.RawValue == String {
    self.init(wrappedValue: setting.initialValue, setting.key)
  }

  init(_ setting: Setting<Value>) where Value == String {
    self.init(wrappedValue: setting.initialValue, setting.key)
  }

  init(_ setting: Setting<Value>) where Value == Int {
    self.init(wrappedValue: setting.initialValue, setting.key)
  }

  init(_ setting: Setting<Value>) where Value == Bool {
    self.init(wrappedValue: setting.initialValue, setting.key)
  }
}

/// The app's preferences. Those for receipts start as `ReceiptPreferences.standard`.
nonisolated enum Settings {
  /// How people are asked to pay, unless they have a way of their own.
  static let defaultPaymentMethod = Setting("defaultPaymentMethod", initially: PaymentMethod.venmo)

  /// The currency new receipts start with.
  static let defaultCurrency = Setting(
    "defaultCurrency", initially: ReceiptPreferences.standard.currency,
    where: CurrencyCode.isWellFormed)

  /// How new receipts split tax and tip.
  static let adjustmentSplitMethod = Setting(
    "defaultAdjustmentSplitMethod", initially: ReceiptPreferences.standard.adjustmentSplitMethod)

  /// What new receipts suggest tips as a percentage of.
  static let tipBase = Setting("tipBase", initially: ReceiptPreferences.standard.tipBase)

  /// The tip percentages that can be suggested.
  static let tipPercentageRange = 1...100

  /// The three suggested tips, as percentages.
  static let tipPercentages = zip(
    ["tipPercentageLow", "tipPercentageMiddle", "tipPercentageHigh"],
    ReceiptPreferences.standard.suggestedTipPercentages
  ).map { key, initial in Setting(key, initially: initial, in: tipPercentageRange) }

  /// Whether sharing with the group sends each person's breakdown along with the receipt's.
  static let groupShareIncludesEveryBreakdown = Setting(
    "groupShareIncludesEveryBreakdown", initially: false)
}

nonisolated extension ReceiptPreferences {
  /// The preferences the person has chosen in Settings.
  static func current(in defaults: UserDefaults = .standard) -> ReceiptPreferences {
    ReceiptPreferences(
      adjustmentSplitMethod: Settings.adjustmentSplitMethod.value(in: defaults),
      tipBase: Settings.tipBase.value(in: defaults),
      suggestedTipPercentages: Settings.tipPercentages.map { $0.value(in: defaults) },
      currency: Settings.defaultCurrency.value(in: defaults))
  }
}

/// Whether reads use the sample receipt instead of Private Cloud Compute, so the simulator and
/// testers can read without PCC or its quota. Only testing builds can; it starts on in development.
nonisolated enum SampleReceipts {
  static let key = "TestingSampleReceipts"

  static var isEnabled: Bool {
    isEnabled(in: BuildChannel.current, defaults: .standard)
  }

  static func isEnabled(in channel: BuildChannel, defaults: UserDefaults) -> Bool {
    guard channel.isTesting else { return false }
    return defaults.object(forKey: key) as? Bool ?? isOnByDefault(in: channel)
  }

  static func isOnByDefault(in channel: BuildChannel) -> Bool {
    channel == .development
  }
}
