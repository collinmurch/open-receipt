import SplitKit
import SwiftUI

/// The badge on whoever paid the receipt, which opens a menu of the people on it to say someone
/// else did.
struct PayerMenu: View {
  let participants: [ReceiptParticipant]
  let payer: ReceiptParticipant
  let onChoose: (ReceiptParticipant.ID) -> Void

  var body: some View {
    Menu {
      Section("Paid by") {
        // Toggles rather than a picker, which would drop the section's title.
        ForEach(participants) { participant in
          Toggle(participant.displayName, isOn: isPayer(participant))
        }
      }
    } label: {
      PaidBadge(style: .tint, opensMenu: true)
        // The badge is small, so what's around it opens the menu too.
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Paid by")
    .accessibilityValue(payer.displayName)
  }

  private func isPayer(_ participant: ReceiptParticipant) -> Binding<Bool> {
    Binding {
      participant.id == payer.id
    } set: { isOn in
      // Choosing whoever already paid turns them off, which leaves them the payer.
      if isOn { onChoose(participant.id) }
    }
  }
}
