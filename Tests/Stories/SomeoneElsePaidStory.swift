import Testing

/// As someone whose friend picked up the bill, I want to say they paid, so that I pay them back
/// my share instead of asking everyone for money I'm not owed.
@Suite(.serialized)
final class SomeoneElsePaidStory: Story {
  @Test func iPayThemBackInsteadOfRequestingFromEveryone() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    addSomeone("Will")
    splitWithJillian()
    tap("Ready for Payments")
    see("Paid by", showing: "Me")

    choosePayer("Jillian")

    tap("Add Payment Method")
    tap("Select Venmo")
    type("jillian-k", into: "username")
    tap("Close")
    see("Jillian, Venmo @jillian-k")
    see("Pay Jillian $210.12")
    see("Will, Owes nothing")
    dontSee("Request")

    relaunch()
    tap("Comedy Cellar")
    see("Paid by", showing: "Jillian")
    see("Pay Jillian $210.12")

    choosePayer("Me")
    see("Request $50.09")
    dontSee("Pay Jillian")
  }

  @Test func theirPagesSayWhoOwesWhom() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    addSomeone("Will")
    splitWithJillian()
    tap("Clear Selection")
    tap("Will")
    tap("Wings Single")
    tap("Ready for Payments")

    choosePayer("Jillian")
    see("Will, Owes Jillian")
    goBack()

    tap("People")
    tap("Jillian")
    see("You owe $210.12")
    goBack()
    tap("Will")
    // $16.33 and the cent left over, which I pay last.
    see("Share $16.34, paid by Jillian")
  }

  @Test func takingThemOffTheReceiptMakesMeThePayerAgain() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    addSomeone("Will")
    splitWithJillian()
    tap("Ready for Payments")
    choosePayer("Jillian")

    tap("Jillian")
    tap("Remove From Receipt")
    see("They paid, so the receipt will say you did instead.")
    tap("Remove")

    see("Paid by", showing: "Me")
    see("Assign all items before sending requests.")
    dontSee("Pay Jillian")
  }
}
