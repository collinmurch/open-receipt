import Testing

/// As the person who paid, I want to split one item into parts, so that people who shared it
/// each pay for theirs, and to put them back together if I change my mind.
@Suite(.serialized)
final class SplittingAnItemStory: Story {
  @Test func anItemSplitsIntoPartsThatAddUpToItAndGoBackTogether() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()

    tap("Edit")
    tap("Mid East Combo")
    tap("Split Into Multiple Items")
    tap("Increment")
    see("Creates 3 items: 1 at $7.34 and 2 at $7.33.")
    tap("Split")

    see("Mid East Combo (1/3), Quantity 0.333, $7.34")
    see("Mid East Combo (2/3), Quantity 0.333, $7.33")
    see("Mid East Combo (3/3), Quantity 0.333, $7.33")

    tap("Mid East Combo (2/3)")
    tap("Recombine Split Items")

    see("Mid East Combo, Quantity 1, $22.00")
    dontSee("Mid East Combo (1/3)")
  }
}
