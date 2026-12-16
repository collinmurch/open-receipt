import Foundation
import Testing

@testable import SplitKit

struct ParticipantShortNamesTests {
  @Test func usesFirstNameWhenUnique() {
    let alex = participant("Alex Smith")
    let sam = participant("Sam Jones")

    let names = ParticipantShortNames.names(for: [alex, sam])

    #expect(names[alex.id] == "Alex")
    #expect(names[sam.id] == "Sam")
  }

  @Test func addsLastInitialForSharedFirstName() {
    let smith = participant("Alex Smith")
    let jones = participant("Alex Jones")

    let names = ParticipantShortNames.names(for: [smith, jones])

    #expect(names[smith.id] == "Alex S.")
    #expect(names[jones.id] == "Alex J.")
  }

  @Test func addsLettersUntilLastNamesDiffer() {
    let smith = participant("Alex Smith")
    let smythe = participant("Alex Smythe")

    let names = ParticipantShortNames.names(for: [smith, smythe])

    #expect(names[smith.id] == "Alex Smi.")
    #expect(names[smythe.id] == "Alex Smy.")
  }

  @Test func disambiguatesEachMemberAgainstWholeGroup() {
    let smith = participant("Alex Smith")
    let smythe = participant("Alex Smythe")
    let jones = participant("Alex Jones")

    let names = ParticipantShortNames.names(for: [smith, smythe, jones])

    #expect(names[smith.id] == "Alex Smi.")
    #expect(names[smythe.id] == "Alex Smy.")
    #expect(names[jones.id] == "Alex J.")
  }

  @Test func matchesFirstNamesCaseInsensitively() {
    let upper = participant("Alex Smith")
    let lower = participant("alex Jones")

    let names = ParticipantShortNames.names(for: [upper, lower])

    #expect(names[upper.id] == "Alex S.")
    #expect(names[lower.id] == "alex J.")
  }

  @Test func fallsBackToFullLastNameWhenOneIsPrefixOfAnother() {
    let smith = participant("Alex Smith")
    let smithers = participant("Alex Smithers")

    let names = ParticipantShortNames.names(for: [smith, smithers])

    #expect(names[smith.id] == "Alex Smith")
    #expect(names[smithers.id] == "Alex Smithe.")
  }

  @Test func fallsBackToFullNameForIdenticalNames() {
    let first = participant("Alex Smith")
    let second = participant("Alex Smith")

    let names = ParticipantShortNames.names(for: [first, second])

    #expect(names[first.id] == "Alex Smith")
    #expect(names[second.id] == "Alex Smith")
  }

  @Test func keepsSingleWordNames() {
    let me = participant("Me")

    #expect(ParticipantShortNames.names(for: [me])[me.id] == "Me")
  }

  @Test func usesMultiWordLastName() {
    let vanDyke = participant("Alex Van Dyke")
    let vance = participant("Alex Vance")

    let names = ParticipantShortNames.names(for: [vanDyke, vance])

    #expect(names[vanDyke.id] == "Alex Van D.")
    #expect(names[vance.id] == "Alex Vanc.")
  }

  private func participant(_ name: String) -> ReceiptParticipant {
    ReceiptParticipant(id: UUID(), source: .manual, displayName: name)
  }
}
