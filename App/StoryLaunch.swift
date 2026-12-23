import ReceiptKit

#if DEBUG
  import Foundation
  import Security
  import UIKit

  /// How the stories in `Tests/Stories` launch the app: the app as it ships, with only what a
  /// simulator can't do scripted. Reads come from fixtures instead of Private Cloud Compute, and
  /// Contacts can't be read, so no system prompt covers the app. `make sim e2e=1` launches the
  /// same way, for looking at what a story sees.
  ///
  /// A story passes these in the launch environment:
  /// - `STORY_READS`: fixture paths separated by `:`, which the app's reads return in order, the
  ///   last one repeating. A fixture is a receipt, or `{"error": "<ReceiptParserError case>"}`.
  /// - `STORY_NEW_USER`: `1` erases everything the app keeps first, even what outlives deleting
  ///   it, so the story starts as someone who has never used the app. A relaunch leaves it out.
  /// - `STORY_FREE_READS_USED`: how many free reads that new user has used already, so a story
  ///   about running out doesn't spend minutes reading receipts first.
  struct StoryLaunch {
    let reads: [Read]
    let startsAsNewUser: Bool
    let freeReadsUsed: Int

    static let launched: StoryLaunch? = {
      let environment = ProcessInfo.processInfo.environment
      guard let paths = environment["STORY_READS"] else { return nil }
      do {
        return StoryLaunch(
          reads: try paths.split(separator: ":").map { try Read(contentsOf: String($0)) },
          startsAsNewUser: environment["STORY_NEW_USER"] == "1",
          freeReadsUsed: environment["STORY_FREE_READS_USED"].flatMap { Int($0) } ?? 0)
      } catch {
        preconditionFailure("Couldn't load the story's reads from \(paths): \(error)")
      }
    }()

    /// Erases what the app keeps when the story starts as a new user. Call it before anything
    /// reads storage, since stores keep what they first read.
    func prepare() {
      quickenAnimations()
      guard startsAsNewUser else { return }
      try? FileManager.default.removeItem(
        at: URL.applicationSupportDirectory.appending(path: "OpenReceipt"))
      if let domain = Bundle.main.bundleIdentifier {
        UserDefaults.standard.removePersistentDomain(forName: domain)
      }
      // Free reads are kept in the keychain and iCloud so that reinstalling doesn't reset them.
      SecItemDelete(
        [
          kSecClass: kSecClassGenericPassword,
          kSecAttrSynchronizable: kSecAttrSynchronizableAny,
        ] as CFDictionary)
      let iCloud = NSUbiquitousKeyValueStore.default
      for key in iCloud.dictionaryRepresentation.keys { iCloud.removeObject(forKey: key) }
      if freeReadsUsed > 0 {
        FreeReadStore.live.save(Set((1...freeReadsUsed).map { "story-\($0)" }))
      }
    }

    /// Plays animations in a tenth of their time, since a tap during one can be lost and a story
    /// doesn't wait for the app to go idle. They still run, since turned off, a screen can leave
    /// without saying it disappeared.
    private func quickenAnimations() {
      NotificationCenter.default.addObserver(
        forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: .main
      ) { notification in
        let window = notification.object as? UIWindow
        MainActor.assumeIsolated { window?.layer.speed = 10 }
      }
    }

    var services: AppServices {
      AppServices(
        receipts: .live, people: .live, contacts: .unavailable, parsing: parsingClient,
        connectivity: .live, readActivity: .live)
    }

    /// Returns each read in turn, streaming receipts quickly the way a live read writes them.
    private var parsingClient: ReceiptParsingClient {
      let reads = reads
      let next = Locked(0)
      return ReceiptParsingClient { _, onPreview in
        let index = next.withLock { index in
          defer { index += 1 }
          return min(index, reads.count - 1)
        }
        switch reads[index] {
        case .receipt(let receipt):
          return try await ReceiptParsingClient.streaming(
            receipt, pacing: .milliseconds(20), onPreview: onPreview)
        case .failure(let error):
          try await Task.sleep(for: .milliseconds(200))
          throw error
        }
      }
    }

    /// What one read returns.
    enum Read {
      case receipt(ParsedReceipt)
      case failure(ReceiptParserError)

      init(contentsOf path: String) throws {
        let fixture = try JSONDecoder().decode(
          Fixture.self, from: Data(contentsOf: URL(filePath: path)))
        if let error = fixture.error {
          self = .failure(try Self.error(named: error))
        } else {
          self = .receipt(fixture.receipt)
        }
      }

      private static func error(named name: String) throws -> ReceiptParserError {
        switch name {
        case "connectionUnavailable": .connectionUnavailable
        case "serviceUnavailable": .serviceUnavailable
        case "timedOut": .timedOut
        case "refused": .refused
        case "tooManyPages": .tooManyPages
        case "quotaLimitReached": .quotaLimitReached(resetDate: nil)
        default: throw StoryLaunchError.unknownError(name)
        }
      }
    }

    /// A read fixture, written the way a receipt is printed.
    private struct Fixture: Decodable {
      struct Item: Decodable {
        let description: String
        var quantity: Double?
        let lineTotal: Money
      }

      var error: String?
      var merchant: String?
      var date: String?
      var currency: String?
      var subtotal: Money?
      var tax: Money?
      var tip: Money?
      var savings: Money?
      var total: Money?
      var items: [Item]?

      var receipt: ParsedReceipt {
        ParsedReceipt(
          merchantName: merchant ?? "",
          date: date ?? "",
          subtotal: subtotal ?? 0,
          tax: tax ?? 0,
          tip: tip ?? 0,
          savings: savings ?? 0,
          total: total ?? 0,
          currency: currency ?? "USD",
          items: (items ?? []).map {
            ReceiptItem(
              description: $0.description, quantity: $0.quantity ?? 1, lineTotal: $0.lineTotal)
          })
      }
    }
  }

  enum StoryLaunchError: Error {
    case unknownError(String)
  }
#endif
