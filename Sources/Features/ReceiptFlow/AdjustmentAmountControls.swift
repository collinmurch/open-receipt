import ReceiptKit
import SplitKit
import SwiftUI

/// Whether an adjustment is entered as an amount or as a percentage of the items.
nonisolated enum AdjustmentInputMode: CaseIterable, Identifiable {
  case amount
  case percentage

  var id: Self { self }

  func label(currencyCode: String) -> String {
    switch self {
    case .amount: ReceiptCurrency.symbol(currencyCode)
    case .percentage: "%"
    }
  }
}

/// A choice between an adjustment's presets and a custom amount.
nonisolated enum AdjustmentChoice: Hashable {
  case preset(AdjustmentPreset)
  case custom

  /// The choice of the preset at `percentage`, or custom when it's `nil` or none of `presets`.
  init(percentage: Int?, presets: [AdjustmentPreset]) {
    let preset = percentage.flatMap { percentage in
      presets.first { $0.percentage == percentage }
    }
    self = preset.map(Self.preset) ?? .custom
  }

  /// The chosen preset's percentage, or `nil` for a custom amount or a preset that isn't one.
  var percentage: Int? {
    guard case .preset(let preset) = self else { return nil }
    return preset.percentage
  }
}

extension Binding<AdjustmentChoice> {
  /// The choice, focusing `field` when custom is chosen, once its field has replaced the amount.
  func focusingCustom<Field: Hashable & Sendable>(
    _ field: Field,
    in focus: FocusState<Field?>.Binding
  ) -> Binding<AdjustmentChoice> {
    Binding(
      get: { wrappedValue },
      set: { choice, transaction in
        self.transaction(transaction).wrappedValue = choice
        if choice == .custom { Task { focus.wrappedValue = field } }
      })
  }
}

/// A segmented control choosing one of an adjustment's presets or a custom amount.
struct AdjustmentChoicePicker: View {
  let title: String
  let presets: [AdjustmentPreset]
  @Binding var choice: AdjustmentChoice

  var body: some View {
    Picker(title, selection: $choice) {
      ForEach(presets, id: \.self) { preset in
        Text(preset.title).tag(AdjustmentChoice.preset(preset))
      }
      Text("Custom").tag(AdjustmentChoice.custom)
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .sensoryFeedback(.selection, trigger: choice)
  }
}

/// An adjustment's row: its amount shown as it is for a preset, and entered as `field` when
/// custom.
struct AdjustmentAmountRow<Field: Hashable & Sendable, Label: View>: View {
  let title: String
  @Binding var amount: Money
  let isCustom: Bool
  let currencyCode: String
  let focus: FocusState<Field?>.Binding
  let field: Field
  @ViewBuilder let label: Label

  var body: some View {
    LabeledContent {
      value
    } label: {
      label
    }
  }

  @ViewBuilder
  private var value: some View {
    if isCustom {
      CurrencyAmountField(value: $amount, currencyCode: currencyCode)
        .multilineTextAlignment(.trailing)
        .focused(focus, equals: field)
        .accessibilityLabel(title)
    } else {
      Text(amount.decimal, format: .currency(code: currencyCode))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .contentTransition(.numericText(value: Double(amount)))
    }
  }
}

extension View {
  /// Makes a tap anywhere on the view choose a custom amount, so a row's padding answers the tap
  /// too. Pass a choice made with `focusingCustom(_:in:)` to focus the amount's field as well.
  func choosesCustomAmount(_ choice: Binding<AdjustmentChoice>) -> some View {
    contentShape(.rect)
      .onTapGesture {
        withAnimation(.settle) { choice.wrappedValue = .custom }
      }
  }
}
