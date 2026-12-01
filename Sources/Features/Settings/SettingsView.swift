import SwiftUI

struct SettingsView: View {
  @AppStorage(PaymentSettings.defaultMethodKey) private var defaultPaymentMethod =
    PaymentSettings.initialDefaultMethod
  @AppStorage(CurrencySettings.defaultCodeKey) private var defaultCurrencyCode =
    CurrencySettings.initialDefaultCode
  @AppStorage(AdjustmentSplitSettings.defaultMethodKey) private var defaultAdjustmentSplitMethod =
    AdjustmentSplitSettings.initialDefaultMethod
  @AppStorage(TipSettings.baseKey) private var tipBase = TipSettings.initialBase
  @State private var isUnlockPresented = false
  @State private var restoreMessage: String?
  @State private var isRemoveConfirmationPresented = false
  @Environment(ReadingAccess.self) private var access

  var body: some View {
    Form {
      Section {
        Picker("Split Extras", selection: $defaultAdjustmentSplitMethod) {
          ForEach(ReceiptAdjustmentSplitMethod.allCases) { method in
            Text(method.title)
              .tag(method)
          }
        }
        .pickerStyle(.menu)
      } header: {
        Text("Default Split")
      } footer: {
        Text("Extras are the tax, tip, savings, and anything else on a receipt’s total.")
      }

      Section {
        Picker("Payment Method", selection: $defaultPaymentMethod) {
          ForEach(PaymentMethod.allCases) { method in
            Label {
              Text(method.title)
            } icon: {
              PaymentMethodIcon(method: method)
            }
            .tag(method)
          }
        }
        .labelsHidden()
        .pickerStyle(.inline)
      } header: {
        Text("Default Payment Method")
      }

      Section {
        NavigationLink {
          ReceiptCurrencyPicker(selection: $defaultCurrencyCode)
        } label: {
          LabeledContent(
            "Currency", value: ReceiptCurrency.localizedName(defaultCurrencyCode))
        }
      } header: {
        Text("Default Currency")
      }

      Section {
        ForEach(Array(zip(TipSettings.percentageKeys, TipSettings.initialPercentages)), id: \.0) {
          key, initial in
          TipPercentageStepper(key: key, initial: initial)
        }
        Picker("Based On", selection: $tipBase) {
          ForEach(TipBase.allCases) { base in
            Text(base.title).tag(base)
          }
        }
        .pickerStyle(.menu)
      } header: {
        Text("Tip Suggestions")
      } footer: {
        Text(tipBaseFooter)
      }

      UnlimitedReadingSection(
        isUnlockPresented: $isUnlockPresented, restoreMessage: $restoreMessage)

      if access.channel.isTesting {
        PurchaseTestingSection(isRemoveConfirmationPresented: $isRemoveConfirmationPresented)
      }

      Section {
        Link(destination: AppLinks.privacyPolicy) {
          Label("Privacy Policy", systemImage: "hand.raised")
        }
        Link(destination: AppLinks.support) {
          Label("Support", systemImage: "questionmark.circle")
        }
      } header: {
        Text("About")
      } footer: {
        Text(
          "Receipts and people stay on this device. Receipt images are read by Apple Intelligence using Private Cloud Compute."
        )
      }
    }
    .scrollContentBackground(.hidden)
    .background { AppBackground() }
    // Presented from the form rather than its sections, which the list can rebuild while
    // something they present is showing.
    .unlimitedReadingSheet(isPresented: $isUnlockPresented)
    .alert(
      "Restore Purchase",
      isPresented: $restoreMessage.isPresent,
      presenting: restoreMessage,
      actions: { _ in Button("OK", role: .cancel) {} },
      message: { Text($0) }
    )
    .alert("Remove Purchase?", isPresented: $isRemoveConfirmationPresented) {
      Button("Remove", role: .destructive) {
        Task { await access.removePurchaseForTesting() }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "This build reads receipts as if unlimited reading was never bought. Buy or restore it to get it back."
      )
    }
    .readableWidth()
    .navigationTitle("Settings")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var tipBaseFooter: String {
    switch tipBase {
    case .beforeTax:
      "New receipts suggest tips as a percentage of the subtotal, before tax. To change one "
        + "receipt, drag Tip below Tax while editing it."
    case .afterTax:
      "New receipts suggest tips as a percentage of the total with tax. To change one receipt, "
        + "drag Tip above Tax while editing it."
    }
  }
}

/// One suggested tip percentage.
private struct TipPercentageStepper: View {
  @AppStorage private var percentage: Int

  init(key: String, initial: Int) {
    _percentage = AppStorage(wrappedValue: initial, key)
  }

  var body: some View {
    Stepper(value: $percentage, in: TipSettings.percentageRange) {
      Text(Double(percentage).formatted(.percent.scale(1)))
        .monospacedDigit()
    }
  }
}

/// Unlocking unlimited reading, restoring the purchase, and the free reads left.
private struct UnlimitedReadingSection: View {
  @Binding var isUnlockPresented: Bool
  @Binding var restoreMessage: String?
  @State private var isRestoring = false
  @Environment(ReadingAccess.self) private var access

  var body: some View {
    Section {
      if access.isUnlocked {
        Label("Unlocked", systemImage: "checkmark.seal.fill")
      } else {
        Button("Unlock Unlimited Reading", systemImage: "infinity") {
          isUnlockPresented = true
        }
      }
      Button(action: restore) {
        HStack {
          Label("Restore Purchase", systemImage: "arrow.clockwise")
          if isRestoring {
            Spacer()
            ProgressView()
          }
        }
      }
      .disabled(isRestoring)
    } header: {
      Text("Unlimited Reading")
    } footer: {
      Text(footer)
    }
  }

  private var footer: String {
    if access.isUnlocked {
      return "Every receipt can be read. Thanks for your support."
    }
    return "\(access.freeReadsLeftDescription). One purchase unlocks unlimited reads."
  }

  private func restore() {
    isRestoring = true
    Task {
      defer { isRestoring = false }
      do {
        try await access.restore()
        restoreMessage = "Unlimited reading is unlocked."
      } catch {
        restoreMessage = error.localizedDescription
      }
    }
  }
}

/// Tools for testing the purchase, shown outside the production App Store.
private struct PurchaseTestingSection: View {
  @Binding var isRemoveConfirmationPresented: Bool
  @AppStorage(SampleReceipts.key) private var storedSampleReceipts: Bool?
  @Environment(ReadingAccess.self) private var access

  var body: some View {
    Section {
      Toggle("Sample Receipts", isOn: sampleReceipts)
      Stepper(value: freeReadsLeft, in: 0...ReadingAccess.freeReadLimit) {
        LabeledContent(
          "Free Reads Left", value: access.isUnlocked ? "Unlimited" : "\(access.freeReadsLeft)")
      }
      .disabled(access.isUnlocked)
      if access.isUnlocked {
        Button("Remove Purchase", role: .destructive) { isRemoveConfirmationPresented = true }
      }
    } header: {
      Text("Testing")
    } footer: {
      Text("Sample receipts read without Private Cloud Compute.")
    }
  }

  private var sampleReceipts: Binding<Bool> {
    Binding(
      get: { storedSampleReceipts ?? SampleReceipts.isOnByDefault(in: access.channel) },
      set: { storedSampleReceipts = $0 })
  }

  private var freeReadsLeft: Binding<Int> {
    Binding(
      get: { access.freeReadsLeft },
      set: { access.setFreeReadsLeftForTesting($0) })
  }
}

enum AppLinks {
  static let privacyPolicy = URL(
    string: "https://github.com/collinmurch/open-receipt/blob/main/PRIVACY.md")!
  static let support = URL(string: "https://github.com/collinmurch/open-receipt/issues")!
}
