import ReceiptKit
import SplitKit
import SwiftUI

/// One person's share on a card, filled like a list row, with what to do about it below.
/// Tapping the person opens their contact, when they have one, and anywhere else on the card their
/// breakdown.
struct ReceiptShareCard<Actions: View>: View {
  let share: ReceiptParticipantShare
  /// What the card says under the person's name.
  let caption: ShareCaption?
  /// Whether to mark the person as the one who paid.
  let showsPaid: Bool
  /// Drawn as the paid mark, to change who paid. Without it, the mark is only a label.
  let payerMenu: PayerMenu?
  let showsTotal: Bool
  let currency: String
  let onOpenContact: (() -> Void)?
  /// Opens the share's breakdown, once there is one.
  let onOpenBreakdown: (() -> Void)?
  @ViewBuilder let actions: Actions
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    // Accessibility sizes stack the total under the person, giving each the card's full width.
    let isStacked = dynamicTypeSize.isAccessibilitySize
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
      : AnyLayout(HStackLayout(spacing: 12))
    VStack(spacing: 20) {
      layout {
        Group {
          if let onOpenContact {
            Button(action: onOpenContact) {
              identity
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Show this person’s contact")
            // The middle can be under the paid mark's menu, so this points at the avatar instead.
            .accessibilityActivationPoint(UnitPoint(x: 0.08, y: 0.5))
          } else {
            identity
              .allowsHitTesting(false)
              .accessibilityElement(children: .combine)
          }
        }
        // Outside the button, so the space after the name belongs to the card.
        .frame(maxWidth: .infinity, alignment: .leading)

        total(alignment: isStacked ? .leading : .trailing)
      }

      actions
    }
    .overlayPreferenceValue(PaidMarkBounds.self) { bounds in
      GeometryReader { proxy in
        if let payerMenu, let bounds {
          let frame = proxy[bounds]
          payerMenu
            .fixedSize()
            .position(x: frame.midX, y: frame.midY)
        }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity)
    .background {
      // Behind the card's other controls, which take the taps on them first.
      Button {
        onOpenBreakdown?()
      } label: {
        Color.clear
      }
      .buttonStyle(ShareCardButtonStyle())
      .allowsHitTesting(onOpenBreakdown != nil)
      // The total stands for it, since it says what opens and isn't under anything else.
      .accessibilityHidden(true)
    }
  }

  /// The share's total, which lets taps through to the card and opens the breakdown for VoiceOver.
  @ViewBuilder
  private func total(alignment: HorizontalAlignment) -> some View {
    let total = VStack(alignment: alignment, spacing: 2) {
      ShareTotalText(amount: showsTotal ? share.total : nil, currency: currency)
      Text(share.itemCountText)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .allowsHitTesting(false)
    .accessibilityElement(children: .combine)
    if let onOpenBreakdown {
      total
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Show this person’s breakdown")
        .accessibilityAction(.default, onOpenBreakdown)
    } else {
      total
    }
  }

  private var identity: some View {
    HStack(spacing: 12) {
      ContactAvatarView(
        name: share.participant.displayName,
        contactIdentifier: share.participant.source.contactIdentifier)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(share.participant.displayName)
          if showsPaid { paidMark }
        }
        switch caption {
        case .destination(let destination, let blankMethod):
          PaymentDestinationCaption(destination: destination, blankMethod: blankMethod)
        case .debt(let text):
          Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
        case nil:
          EmptyView()
        }
      }
    }
  }

  /// The paid badge, or the space the menu drawn over it takes. The menu can't be in the name's
  /// row itself, since that's inside the button that opens the contact.
  @ViewBuilder
  private var paidMark: some View {
    if payerMenu == nil {
      PaidBadge(style: .tint)
    } else {
      PaidBadge(style: .tint, opensMenu: true)
        .hidden()
        .anchorPreference(key: PaidMarkBounds.self, value: .bounds) { $0 }
    }
  }
}

/// Fills a share card, darker while it's pressed, as a list row is.
private struct ShareCardButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        Color(configuration.isPressed ? .systemGray4 : .secondarySystemGroupedBackground),
        in: .rect(cornerRadius: ShareCard.cornerRadius)
      )
      .contentShape(.rect(cornerRadius: ShareCard.cornerRadius))
  }
}

enum ShareCard {
  static let cornerRadius: CGFloat = 22
}

/// Where a share card's paid mark goes, for the menu drawn over it.
private struct PaidMarkBounds: PreferenceKey {
  static let defaultValue: Anchor<CGRect>? = nil

  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = value ?? nextValue()
  }
}

/// What a share card says under a person's name.
enum ShareCaption {
  /// Where money to or from them goes, or that nothing says where, with their chosen payment
  /// method when that's left blank.
  case destination(PaymentDestination?, blankMethod: PaymentMethod?)
  /// Whom they owe, when it's not the person using the app.
  case debt(String)
}

/// Marks who paid the receipt.
struct PaidBadge<Style: ShapeStyle>: View {
  let style: Style
  /// Whether to show that tapping it opens a menu.
  var opensMenu = false

  var body: some View {
    HStack(spacing: 3) {
      Text("Paid")
      if opensMenu {
        Image(systemName: "chevron.down")
          .imageScale(.small)
      }
    }
    .font(.caption2.weight(.semibold))
    .fixedSize()
    .foregroundStyle(style)
    .padding(.horizontal, 6)
    .padding(.vertical, 1)
    .background(style.opacity(0.12), in: .capsule)
  }
}

/// A share's payment request, or the payment for the owner's own share.
struct ShareRequestButton: View {
  let request: PaymentRequest
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      GlassActionLabel(title: request.title, systemImage: request.systemImage, isCompact: true)
        .foregroundStyle(.white)
    }
    .glassCapsule(tint: request.method.prominentColor)
  }
}

/// A person's share, or a dash while unassigned items keep the share from being final.
struct ShareTotalText: View {
  let amount: Money?
  let currency: String

  var body: some View {
    Group {
      if let amount {
        Text(amount.decimal, format: .currency(code: currency))
      } else {
        Text("—")
          .foregroundStyle(.secondary)
          .accessibilityLabel("Total unavailable")
      }
    }
    .font(.body.monospacedDigit())
    .fontWeight(.semibold)
  }
}

/// Where a person's payment requests go, or a warning when they have no payment method or
/// their chosen one is blank.
struct PaymentDestinationCaption: View {
  let destination: PaymentDestination?
  let blankMethod: PaymentMethod?

  var body: some View {
    if let destination {
      Text("\(destination.method.title) \(destination.displayValue)")
        .font(.caption)
        .foregroundStyle(.secondary)
    } else {
      Text(blankMethod?.blankMessage ?? "No payment method set")
        .font(.caption)
        .foregroundStyle(.orange)
    }
  }
}
