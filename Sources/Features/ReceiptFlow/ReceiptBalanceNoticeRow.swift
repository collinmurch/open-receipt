import ReceiptKit
import SplitKit
import SwiftUI

/// A notice's explanation and its fixes, shown in a row below the receipt's totals.
struct ReceiptBalanceNoticeRow: View {
  let notice: ReceiptBalanceNotice
  let currencyCode: String
  let perform: (ReceiptBalanceNotice.Action) -> Void

  var body: some View {
    VStack(spacing: 12) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Image(systemName: "plusminus.circle.fill")
          .font(.body)
          .foregroundStyle(.orange)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(notice.title)
            .font(.subheadline.weight(.semibold))
          Text(notice.message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      actions
        .frame(maxWidth: .infinity)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .contain)
  }

  /// The fixes side by side on one line each, or stacked and wrapping when that doesn't fit.
  private var actions: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) { actionButtons }
        .lineLimit(1)
      VStack(spacing: 8) { actionButtons }
        .multilineTextAlignment(.center)
    }
  }

  private var actionButtons: some View {
    ForEach(Array(notice.actions.enumerated()), id: \.element) { index, action in
      let isPrimary = index == 0
      Button {
        perform(action)
      } label: {
        if case .addItem = action {
          Label(title(of: action), systemImage: "plus")
            .labelStyle(.titleAndIcon)
        } else {
          Text(title(of: action))
        }
      }
      .buttonStyle(.bordered)
      .buttonBorderShape(.capsule)
      .controlSize(.small)
      .fontWeight(isPrimary ? .semibold : .regular)
      .tint(isPrimary ? Color.orange : Color.gray)
      .foregroundStyle(isPrimary ? Color.orange : Color.primary)
    }
  }

  private func title(of action: ReceiptBalanceNotice.Action) -> String {
    switch action {
    case .addItem: "Add Item"
    case .setSubtotal(let amount): "Set Subtotal to \(formatted(amount))"
    case .setTotal(let amount): "Set Total to \(formatted(amount))"
    }
  }

  private func formatted(_ amount: Money) -> String {
    amount.formatted(.currency(code: currencyCode))
  }
}
