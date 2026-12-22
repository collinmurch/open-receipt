import ReceiptKit
import SwiftUI

/// Opens a receipt from a person's page. A link creates its destination along with the link, on
/// every update of the page, so the receipt's model, which reads the whole receipt, is only made
/// here once the link is followed.
struct PersonReceiptDestination: View {
  let input: ReceiptFlowInput
  @Environment(AppServices.self) private var services
  @Environment(ReceiptRecognitionCenter.self) private var recognitions

  var body: some View {
    ReceiptFlowView(input: input, services: services, recognitions: recognitions)
  }
}

/// A receipt on a person's page, with who owes whom on it in place of the receipt's total.
struct PersonReceiptRow: View {
  let receipt: PersonReceipt

  var body: some View {
    HStack(spacing: 12) {
      ReceiptMonogramTile(
        style: receipt.summary.backgroundStyle,
        initials: receipt.summary.merchantName.flatMap(ReceiptMonogram.initials),
        systemImage: "receipt")
      VStack(alignment: .leading, spacing: 2) {
        Text(receipt.summary.merchantTitle)
          .lineLimit(1)
        if let date {
          Text(date)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 8)
      owedValue
    }
  }

  @ViewBuilder
  private var owedValue: some View {
    switch receipt.standing {
    case .owesYou(let amount):
      owed(amount, isHighlighted: true, label: "Owes \(formatted(amount))")
    case .youOwe(let amount):
      owed(
        amount, caption: "You owe", isHighlighted: true, label: "You owe \(formatted(amount))")
    case .owesPayer(let amount, let payer):
      owed(
        amount, caption: "Paid by \(payer)", isHighlighted: false,
        label: "Share \(formatted(amount)), paid by \(payer)")
    case nil:
      ShareTotalText(amount: nil, currency: receipt.currency)
    }
  }

  /// `amount` over `caption`, highlighted when it's still to settle with the person using the app,
  /// and read out as `label`.
  private func owed(
    _ amount: Money, caption: String? = nil, isHighlighted: Bool, label: String
  ) -> some View {
    VStack(alignment: .trailing, spacing: 2) {
      Text(amount.decimal, format: .currency(code: receipt.currency))
        .font(.body.monospacedDigit().weight(.semibold))
        .foregroundStyle(isHighlighted && amount != 0 ? Color.orange : Color.secondary)
      if let caption {
        Text(caption)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
  }

  private func formatted(_ amount: Money) -> String {
    amount.formatted(.currency(code: receipt.currency))
  }

  private var date: String? {
    receipt.summary.localDate.flatMap { ReceiptLibraryDateFormatter.formatted(localDate: $0) }
  }
}
