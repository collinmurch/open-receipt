import ReceiptKit
import SwiftUI

struct ReceiptItemEditorView: View {
  private nonisolated enum Field: Hashable {
    case name
    case quantity
    case lineTotal
  }

  @Binding var item: ReceiptDraftItem
  /// The display currency code the item's amounts are formatted with.
  let currency: String
  /// The parts split from the same item as this one, including it, or none.
  let splitParts: [ReceiptDraftItem]
  /// The names of the people recombining would share the whole item evenly between, when the
  /// parts are shared by different people, or `nil` when recombining changes no one's share.
  let recombinedSharerNames: [String]?
  let onSplit: (Int) -> Void
  let onRecombine: () -> Void
  let onDelete: () -> Void
  /// Whether the item was blank when opened, which keeps the title from changing while typing.
  @State private var isNew: Bool
  @State private var isSplitPresented = false
  @State private var isDeleteConfirmationPresented = false
  @State private var isRecombineConfirmationPresented = false
  @FocusState private var focusedField: Field?
  @Environment(\.dismiss) private var dismiss

  init(
    item: Binding<ReceiptDraftItem>,
    currency: String,
    splitParts: [ReceiptDraftItem],
    recombinedSharerNames: [String]? = nil,
    onSplit: @escaping (Int) -> Void,
    onRecombine: @escaping () -> Void,
    onDelete: @escaping () -> Void
  ) {
    _item = item
    self.currency = currency
    self.splitParts = splitParts
    self.recombinedSharerNames = recombinedSharerNames
    self.onSplit = onSplit
    self.onRecombine = onRecombine
    self.onDelete = onDelete
    _isNew = State(initialValue: item.wrappedValue.description.isEmpty)
  }

  var body: some View {
    let issues = item.issues

    Form {
      Section {
        TextField("Name", text: $item.description, axis: .vertical)
          .lineLimit(1...3)
          .focused($focusedField, equals: .name)
          .onChange(of: item.description) { _, name in
            guard name.contains(where: \.isNewline) else { return }
            item.description = Self.singleLine(name)
            // A multi-line field takes Return as a line break rather than a submit.
            focusedField = .quantity
          }
        LabeledContent("Quantity") {
          NumberField(
            "Quantity",
            value: $item.quantity,
            format: .quantity
          )
          .multilineTextAlignment(.trailing)
          .focused($focusedField, equals: .quantity)
          .accessibilityLabel("Quantity")
        }
        .focusesOnTap($focusedField, equals: .quantity)
        LabeledContent("Line Total") {
          HStack {
            CurrencyAmountField(value: $item.lineTotal, currencyCode: currency)
              .multilineTextAlignment(.trailing)
              .focused($focusedField, equals: .lineTotal)
              .accessibilityLabel("Line total")
            Button("Change Sign", systemImage: "plus.forwardslash.minus") {
              item.lineTotal = -item.lineTotal
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(item.lineTotal == 0)
          }
        }
        .focusesOnTap($focusedField, equals: .lineTotal)
      } header: {
        Text("Item")
      } footer: {
        if !issues.isEmpty {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(issues) { issue in
              Text(issue.message)
            }
          }
          .foregroundStyle(.orange)
        }
      }

      Section {
        Button("Split Into Multiple Items", systemImage: "square.split.2x1") {
          isSplitPresented = true
        }
        if !splitParts.isEmpty {
          Button("Recombine Split Items", systemImage: "arrow.trianglehead.merge") {
            if recombinedSharerNames == nil {
              recombine()
            } else {
              isRecombineConfirmationPresented = true
            }
          }
          .confirmationDialog(
            "Recombine Split Items?",
            isPresented: $isRecombineConfirmationPresented,
            titleVisibility: .visible
          ) {
            Button("Recombine") { recombine() }
          } message: {
            if let names = recombinedSharerNames {
              Text(
                "Its parts are shared by different people. Recombined, \(recombinedName) is shared evenly by \(names.formatted(.list(type: .and)))."
              )
            }
          }
        }
      } footer: {
        if let origin = item.splitOrigin, !splitParts.isEmpty {
          if origin.description.isEmpty {
            Text("Puts its ^[\(splitParts.count) part](inflect: true) back together as one item.")
          } else {
            Text(
              "Puts the ^[\(splitParts.count) part](inflect: true) of \(origin.description) back together."
            )
          }
        }
      }

      Section {
        Button("Delete Item", role: .destructive) {
          isDeleteConfirmationPresented = true
        }
        .confirmationDialog(
          "Delete This Item?",
          isPresented: $isDeleteConfirmationPresented,
          titleVisibility: .visible
        ) {
          Button("Delete Item", role: .destructive) {
            onDelete()
            dismiss()
          }
        } message: {
          Text("Its assignments are removed from the split.")
        }
      }
    }
    .readableWidth()
    .navigationTitle(isNew ? "New Item" : "Edit Item")
    .navigationBarTitleDisplayMode(.inline)
    .scrollDismissesKeyboard(.interactively)
    .dismissesKeyboardOnTap()
    .keyboardNavigation($focusedField, through: [.name, .quantity, .lineTotal])
    .onAppear {
      if isNew { focusedField = .name }
    }
    .sheet(isPresented: $isSplitPresented) {
      ReceiptItemSplitSheet(
        item: item,
        currency: currency,
        onSplit: { count in
          isSplitPresented = false
          onSplit(count)
          dismiss()
        })
    }
  }
}

extension ReceiptItemEditorView {
  /// The name the recombined item takes back.
  private var recombinedName: String {
    let name = item.splitOrigin?.description ?? ""
    return name.isEmpty ? "the item" : name
  }

  private func recombine() {
    onRecombine()
    dismiss()
  }
}

nonisolated extension ReceiptItemEditorView {
  /// `name` with each line break replaced by a space, since an item's name is one line.
  static func singleLine(_ name: String) -> String {
    name.split(whereSeparator: \.isNewline).joined(separator: " ")
  }
}

private struct ReceiptItemSplitSheet: View {
  let item: ReceiptDraftItem
  let currency: String
  let onSplit: (Int) -> Void
  @State private var count: Int
  @Environment(\.dismiss) private var dismiss

  init(item: ReceiptDraftItem, currency: String, onSplit: @escaping (Int) -> Void) {
    self.item = item
    self.currency = currency
    self.onSplit = onSplit
    let quantity = item.quantity.isFinite ? Int(item.quantity.rounded()) : 1
    _count = State(initialValue: min(max(quantity, 2), Self.maximumCount))
  }

  private static let maximumCount = 50

  /// What splitting makes, such as "Creates 3 items at $4.00 each." When the total doesn't divide
  /// evenly, it says which parts take the leftover units.
  private func footer(_ lineTotals: [Money]) -> String {
    guard let first = lineTotals.first, let last = lineTotals.last else { return "" }
    guard first != last else {
      return String(
        inflecting:
          "Creates ^[\(lineTotals.count) item](inflect: true) at \(formatted(first)) each.")
    }
    let firstCount = lineTotals.count { $0 == first }
    let lastCount = lineTotals.count - firstCount
    return String(
      inflecting:
        "Creates ^[\(lineTotals.count) item](inflect: true): \(firstCount) at \(formatted(first)) and \(lastCount) at \(formatted(last))."
    )
  }

  private func formatted(_ amount: Money) -> String {
    amount.formatted(.currency(code: currency))
  }

  var body: some View {
    let lineTotals = ReceiptDraft.splitLineTotals(item.lineTotal, into: count, currency: currency)
    let amounts = Set(lineTotals).sorted()

    NavigationStack {
      Form {
        Section {
          Stepper(value: $count, in: 2...Self.maximumCount) {
            LabeledContent("Items") {
              Text(count, format: .number)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
                .animation(.smooth, value: count)
            }
          }
          LabeledContent("Each") {
            Text(amounts.map(formatted).joined(separator: " or "))
              .monospacedDigit()
              .contentTransition(.numericText(value: Double(amounts.first ?? 0)))
              .animation(.smooth, value: count)
          }
        } footer: {
          Text(footer(lineTotals))
        }
      }
      .readableWidth()
      .navigationTitle("Split Item")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .cancel) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Split", systemImage: "checkmark", role: .confirm) { onSplit(count) }
        }
      }
      .sensoryFeedback(trigger: count) { oldCount, newCount in
        newCount > oldCount ? .increase : .decrease
      }
    }
    .presentationDetents([.medium])
  }
}
