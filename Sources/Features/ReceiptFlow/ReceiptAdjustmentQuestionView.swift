import ReceiptKit
import SwiftUI

/// Asks about tax or tip that a read didn't find, before the receipt is split. A segmented
/// control offers the usual answers and a custom amount or percentage, shown in a row like the
/// one the receipt edits it in.
struct ReceiptAdjustmentQuestionView: View {
  @Bindable var draft: ReceiptDraft
  /// Tax or tip, the only adjustments asked about.
  let adjustment: ReceiptTotalAdjustment
  let pages: ReceiptPagesEditor
  private let presets: [AdjustmentPreset]
  /// The tip the total implies, filled in to start with.
  private let impliedTip: Money?
  @State private var choice: AdjustmentChoice
  @State private var customAmount: Money = 0
  @State private var isPagesPresented = false
  @FocusState private var focusedField: ReceiptAmountField?
  @Environment(\.colorScheme) private var colorScheme

  init(draft: ReceiptDraft, adjustment: ReceiptTotalAdjustment, pages: ReceiptPagesEditor) {
    self.draft = draft
    self.adjustment = adjustment
    self.pages = pages
    let presets = Self.presets(for: adjustment, in: draft)
    self.presets = presets
    impliedTip = adjustment == .tip ? draft.impliedTip : nil
    if let impliedTip {
      let units = ReceiptCurrency.minorUnits(impliedTip, code: draft.displayCurrency)
      let preset = presets.first {
        ReceiptCurrency.minorUnits($0.amount, code: draft.displayCurrency) == units
      }
      _choice = State(initialValue: preset.map(AdjustmentChoice.preset) ?? .custom)
      _customAmount = State(initialValue: impliedTip)
    } else {
      _choice = State(initialValue: presets.middle.map(AdjustmentChoice.preset) ?? .custom)
    }
  }

  var body: some View {
    ScrollView {
      content
        .readableWidthFrame()
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    // The content rarely scrolls, so swiping can't dismiss the keyboard. Tapping anywhere the
    // controls don't handle does instead.
    .contentShape(.rect)
    .onTapGesture { focusedField = nil }
    .scrollBounceBehavior(.basedOnSize)
    .scrollDismissesKeyboard(.interactively)
    .keyboardNavigation($focusedField, through: [field])
    .receiptBottomBar { actions }
    .toolbar {
      if !pages.pages.isEmpty {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Receipt Photos", systemImage: "doc.viewfinder") {
            focusedField = nil
            isPagesPresented = true
          }
        }
      }
    }
    .sheet(isPresented: $isPagesPresented) {
      ReceiptPagesView(receiptID: draft.id, editor: pages, style: draft.backgroundStyle)
    }
    .tint(draft.backgroundStyle.accentColor(for: colorScheme))
    .navigationTitle(draft.merchantName.merchantTitle)
    .navigationBarTitleDisplayMode(.inline)
  }

  /// The question and its answer, centered in the space above the buttons.
  private var content: some View {
    VStack(spacing: 32) {
      header
      VStack(spacing: 16) {
        if !presets.isEmpty {
          AdjustmentChoicePicker(
            title: "\(adjustment.title) Amount", presets: presets,
            choice: choiceBinding.animation(.settle))
        }
        VStack(alignment: .leading, spacing: 8) {
          amountRow
          if let detail {
            Text(detail)
              .font(.footnote)
              .foregroundStyle(.secondary)
              .padding(.horizontal, 20)
          }
        }
      }
    }
  }

  /// The amount, drawn like a row of the receipt's list.
  private var amountRow: some View {
    AdjustmentAmountRow(
      title: adjustment.title, amount: Binding(get: { amount }, set: { customAmount = $0 }),
      isCustom: choice == .custom, currencyCode: currency, focus: $focusedField, field: field
    ) {
      Text(adjustment.title)
    }
    .padding(.horizontal, 20)
    .frame(minHeight: 56)
    .background(
      Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous)
    )
    .choosesCustomAmount(choiceBinding)
  }

  private var field: ReceiptAmountField {
    .adjustment(adjustment)
  }

  /// The choice, where choosing custom starts from the amount shown.
  private var choiceBinding: Binding<AdjustmentChoice> {
    Binding(
      get: { choice },
      set: { newChoice in
        if newChoice == .custom { customAmount = amount }
        choice = newChoice
      }
    ).focusingCustom(field, in: $focusedField)
  }

  private var amount: Money {
    guard case .preset(let preset) = choice else { return customAmount }
    return preset.amount
  }

  private var header: some View {
    VStack(spacing: 14) {
      Image(systemName: systemImage)
        .font(.system(size: 54))
        .foregroundStyle(.tint)
        .symbolRenderingMode(.hierarchical)
      VStack(spacing: 6) {
        Text(title)
          .font(.title.bold())
        Text(message)
          .foregroundStyle(.secondary)
      }
      .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
  }

  private var actions: some View {
    GlassEffectContainer(spacing: 12) {
      HStack(spacing: 12) {
        skipButton
        addButton
      }
    }
  }

  private var skipButton: some View {
    Button {
      focusedField = nil
      draft.stopAsking(about: adjustment)
    } label: {
      GlassActionLabel(title: "Skip", systemImage: "chevron.forward")
        .foregroundStyle(.tint)
    }
    .glassCapsule()
  }

  private var addButton: some View {
    ReceiptActionButton(
      title: "Add \(adjustment.title)",
      systemImage: "checkmark",
      tint: draft.backgroundStyle.prominentColor
    ) {
      focusedField = nil
      if adjustment == .tip, let percentage = choice.percentage {
        draft.confirmTip(percentage: percentage)
      } else {
        draft.confirm(adjustment, amount: amount)
      }
    }
    .disabled(amount <= 0)
    .opacity(amount > 0 ? 1 : 0.5)
  }

  private static func presets(
    for adjustment: ReceiptTotalAdjustment,
    in draft: ReceiptDraft
  ) -> [AdjustmentPreset] {
    guard adjustment == .tax else { return draft.tipPresets }
    return draft.impliedTax.map { [AdjustmentPreset(title: "Auto (From Total)", amount: $0)] } ?? []
  }

  private var detail: String? {
    if adjustment == .tax, case .preset = choice {
      return "The total is \(formatted(amount)) more than the items."
    }
    if adjustment == .tip {
      return draft.tipCaption(for: amount, percentage: choice.percentage).map {
        "\(formatted(amount)) is \($0)."
      }
    }
    let base = draft.itemsTotal
    guard base > 0, amount > 0 else { return nil }
    let percentage = (amount.fraction(of: base) * 100).formatted(
      .percent.scale(1).precision(.fractionLength(0...1)))
    return "\(formatted(amount)) is \(percentage) of \(formatted(base)) in items."
  }

  private var title: String {
    adjustment == .tax ? "Tax Not Found" : "Did You Tip?"
  }

  private var message: String {
    if adjustment == .tax {
      return "This receipt doesn’t show any tax. Add it so it’s split with everything else."
    }
    guard let impliedTip else { return "Add a tip so it’s split along with the bill." }
    let parts = draft.adjustments.contains(.tax) ? "subtotal and tax" : "subtotal"
    return "The total is \(formatted(impliedTip)) more than the \(parts), so that’s filled in as "
      + "the tip."
  }

  private var systemImage: String {
    adjustment == .tax ? "doc.text.magnifyingglass" : "heart.circle"
  }

  private var currency: String {
    draft.displayCurrency
  }

  private func formatted(_ amount: Money) -> String {
    amount.formatted(.currency(code: currency))
  }
}
