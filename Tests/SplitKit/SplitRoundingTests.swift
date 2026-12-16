import Testing

@testable import SplitKit

struct SplitRoundingTests {
  @Test func lineSharesAddUpToLine() throws {
    let line = try #require(evenLine(units: 100, count: 3))

    let allocation = SplitRounding.allocate([line], participantCount: 3, last: nil)

    #expect(allocation == [[34, 33, 33]])
  }

  @Test func lastParticipantPaysLeftoverUnitLast() throws {
    let line = try #require(evenLine(units: 100, count: 3))

    let allocation = SplitRounding.allocate([line], participantCount: 3, last: 0)

    #expect(allocation == [[33, 34, 33]])
  }

  @Test func lastParticipantTakesLeftoverSavingFirst() throws {
    let line = try #require(evenLine(units: -100, count: 3))

    let allocation = SplitRounding.allocate([line], participantCount: 3, last: 0)

    #expect(allocation == [[-34, -33, -33]])
  }

  @Test func lineReducesWeightsToLowestTerms() throws {
    let line = try #require(SplitRounding.Line(units: 9, weights: [(0, 20), (1, 40)]))

    #expect(line.shares.map(\.weight) == [1, 2])
    #expect(line.totalWeight == 3)
  }

  @Test func lineWithoutPositiveWeightsIsNil() {
    #expect(SplitRounding.Line(units: 9, weights: [(0, 0), (1, -2)]) == nil)
  }

  @Test func largeAmountsSplitExactly() throws {
    let weights = (0..<20).map { (participant: $0, weight: Int128(1_000_003 + $0 * 7_919)) }
    let line = try #require(SplitRounding.Line(units: 999_999_999_999, weights: weights))

    let allocation = SplitRounding.allocate([line], participantCount: 20, last: nil)

    #expect(allocation[0].reduce(0, +) == 999_999_999_999)
  }

  @Test func hugeWeightsOnHugeAmountsSplitWithoutOverflow() throws {
    let weights = (0..<40).map { (participant: $0, weight: Int128(Int.max) * Int128($0 + 1)) }
    let line = try #require(SplitRounding.Line(units: Int.max / 2, weights: weights))

    let allocation = SplitRounding.allocate([line], participantCount: 40, last: nil)

    #expect(allocation[0].reduce(0, +) == Int.max / 2)
  }

  @Test func scalingKeepsEveryPositiveWeight() throws {
    let weights = [(participant: 0, weight: Int128(1) << 80), (participant: 1, weight: Int128(1))]
    let line = try #require(SplitRounding.Line(units: 10, weights: weights))

    #expect(line.shares.count == 2)
    #expect(line.shares[1].weight > 0)
  }

  private func evenLine(units: Int, count: Int) -> SplitRounding.Line? {
    SplitRounding.Line(units: units, weights: (0..<count).map { ($0, 1) })
  }
}
