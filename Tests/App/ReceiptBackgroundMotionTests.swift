import Foundation
import Testing

@testable import open_receipt

struct ReceiptBackgroundMotionTests {
  private let start = Date(timeIntervalSinceReferenceDate: 1_000)

  @Test func startsFromRestingFrame() {
    let motion = ReceiptBackgroundMotion(origin: start)

    #expect(abs(motion.phase(at: start)) < 0.0001)
  }

  @Test func driftsAfterStarting() {
    let motion = ReceiptBackgroundMotion(origin: start)

    #expect(motion.phase(at: start.addingTimeInterval(2)) != 0)
  }

  @Test func repeatsEachPeriod() {
    let motion = ReceiptBackgroundMotion(origin: start)
    let date = start.addingTimeInterval(5)
    let later = date.addingTimeInterval(ReceiptBackgroundMotion.period)

    #expect(abs(motion.phase(at: later) - motion.phase(at: date)) < 0.0001)
  }

  @Test func sameSeedLaysOutTheSameWash() {
    let seed = UUID()
    let first = ReceiptBackgroundMotion(seed: seed).pattern
    let second = ReceiptBackgroundMotion(seed: seed).pattern

    #expect(first.leadingStart == second.leadingStart)
    #expect(first.trailingEnd == second.trailingEnd)
  }
}
