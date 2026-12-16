import Foundation
import ReceiptKit
import Synchronization

@testable import SplitKit
@testable import open_receipt

extension UserDefaults {
  /// Defaults only the test that makes them reads and writes. Each run removes those the run
  /// before it made, so they don't pile up in the simulator's copy of the app.
  static func isolated() -> UserDefaults {
    _ = leftoversRemoved
    guard let defaults = UserDefaults(suiteName: isolatedPrefix + UUID().uuidString) else {
      preconditionFailure("Only the app's own name or the global domain makes no defaults.")
    }
    return defaults
  }

  private static let isolatedPrefix = "Tests-"

  private static let leftoversRemoved: Void = {
    let preferences = URL.libraryDirectory.appending(path: "Preferences")
    let files = (try? FileManager.default.contentsOfDirectory(atPath: preferences.path)) ?? []
    for file in files where file.hasPrefix(isolatedPrefix) {
      standard.removePersistentDomain(forName: String(file.dropLast(".plist".count)))
    }
  }()
}

extension ReadingAccess {
  /// Access with no purchase that has already spent `used` free reads. Its testing settings are
  /// its own, so a purchase removed in the simulator's app can't unlock it.
  static func locked(used: Int = 0) -> ReadingAccess {
    let reads = used > 0 ? Set((1...used).map { "used-\($0)" }) : []
    return ReadingAccess(
      client: .fixed(isEntitled: false), store: .memory(reads), defaults: .isolated())
  }
}

extension ContactClient {
  /// Contacts that start at `status`, change to `requestedStatus` when access is requested, and
  /// hold `contacts` without photos.
  static func stub(
    status: ContactAuthorization = .authorized,
    requestedStatus: ContactAuthorization? = nil,
    contacts: [ContactSummary] = []
  ) -> ContactClient {
    ContactClient(
      authorizationStatus: { status },
      requestAccess: { requestedStatus ?? status },
      fetchContacts: { identifiers in
        guard let identifiers else { return contacts }
        return contacts.filter { identifiers.contains($0.identifier) }
      },
      fetchAvatar: { _ in nil })
  }
}

extension ReceiptSummary {
  /// A read cafe receipt in the library.
  static func fixture(
    id: UUID = UUID(),
    status: ReceiptDocument.Recognition.Status = .succeeded,
    localDate: String? = "2026-08-11",
    capturedAt: Date = Date(timeIntervalSince1970: 1),
    isUnavailable: Bool = false,
    personIDs: Set<UUID> = []
  ) -> ReceiptSummary {
    ReceiptSummary(
      id: id,
      updatedAt: capturedAt,
      capturedAt: capturedAt,
      backgroundStyle: .mint,
      recognitionStatus: status,
      merchantName: "Cafe",
      localDate: localDate,
      total: 11,
      currency: "USD",
      isUnavailable: isUnavailable,
      unavailableDescription: nil,
      personIDs: personIDs)
  }
}

extension ReceiptStorageClient {
  /// A client whose receipt operations throw `TestError.unused`. Trash operations keep their
  /// no-op defaults. Tests replace the operations they use.
  static let unimplemented = ReceiptStorageClient(
    create: { _, _ in throw TestError.unused },
    createBlank: { _, _ in throw TestError.unused },
    list: { throw TestError.unused },
    load: { _ in throw TestError.unused },
    loadPages: { _ in throw TestError.unused },
    pageURLs: { _ in throw TestError.unused },
    addPages: { _, _ in throw TestError.unused },
    deletePage: { _, _ in throw TestError.unused },
    reorderPages: { _, _ in throw TestError.unused },
    save: { _ in throw TestError.unused },
    delete: { _ in throw TestError.unused })
}

extension ReceiptStorageClient {
  /// A client for reading new scans: it stores each as an unread receipt with no pages, and hands
  /// what's saved to `recorder`.
  static func recognizing(recorder: Recorder<ReceiptDocument>? = nil) -> ReceiptStorageClient {
    var storage = ReceiptStorageClient.unimplemented
    storage.create = { scan, style in .pending(id: scan.id, style: style) }
    storage.list = { [] }
    storage.loadPages = { _ in [] }
    storage.pageURLs = { _ in [] }
    storage.save = { await recorder?.append($0) }
    storage.delete = { _ in }
    return storage
  }
}

extension AppServices {
  /// Services that keep receipts in `receipts` and people in a folder of their own, read every
  /// scan with `parsing`, were never shared Contacts, are always online, and read without any
  /// system activity.
  static func testing(
    receipts: ReceiptStorageClient = .unimplemented,
    people: PeopleFileStorage = .isolated(),
    contacts: ContactClient = .unavailable,
    parsing: ReceiptParsingClient = .sample(pacing: .zero),
    connectivity: ReceiptConnectivity = .immediate,
    readActivity: ReceiptReadActivityClient = .inactive
  ) -> AppServices {
    AppServices(
      receipts: receipts, people: people, contacts: contacts, parsing: parsing,
      connectivity: connectivity, readActivity: readActivity)
  }
}

extension PeopleFileStorage {
  /// Storage in a temporary folder of its own, which it only makes once someone is saved.
  static func isolated() -> PeopleFileStorage {
    PeopleFileStorage(
      rootURL: FileManager.default.temporaryDirectory.appending(
        path: "People-\(UUID().uuidString)", directoryHint: .isDirectory))
  }

  /// Storage whose person using the app is `owner`.
  static func owned(by owner: ReceiptOwner) async throws -> PeopleFileStorage {
    let people = PeopleFileStorage.isolated()
    try await people.setOwner(owner)
    return people
  }
}

extension ReceiptRecognitionCenter {
  /// A center that reads the sample receipt at once and retries a lost connection without
  /// waiting.
  static func testing(
    parsingClient: ReceiptParsingClient = .sample(pacing: .zero),
    storage: ReceiptStorageClient = .recognizing(),
    people: PeopleFileStorage = .isolated(),
    access: ReadingAccess = .unlimited(),
    connectivity: ReceiptConnectivity = .immediate,
    activity: ReceiptReadActivityClient = .inactive
  ) -> ReceiptRecognitionCenter {
    ReceiptRecognitionCenter(
      services: .testing(
        receipts: storage, people: people, parsing: parsingClient, connectivity: connectivity,
        readActivity: activity),
      access: access,
      connectionRetryDelay: .zero)
  }
}

extension ReceiptFlowModel {
  /// A model for `input` that reads through `recognitions`, with its services.
  convenience init(input: ReceiptFlowInput, recognitions: ReceiptRecognitionCenter) {
    self.init(input: input, services: recognitions.services, recognitions: recognitions)
  }
}

extension ReceiptConnectivity {
  /// Always connected.
  static let immediate = ReceiptConnectivity {}

  /// A connection that never returns until the waiting task is cancelled.
  static let offline = ReceiptConnectivity { try? await Task.sleep(for: .seconds(3600)) }
}

/// Lets a test wait for something another task does, such as a read starting, instead of
/// checking again and again.
final class Signal: Sendable {
  private let stream: AsyncStream<Void>
  private let continuation: AsyncStream<Void>.Continuation

  init() {
    (stream, continuation) = AsyncStream.makeStream()
  }

  /// Says it has happened.
  func send() {
    continuation.yield()
  }

  /// Returns once it has happened.
  func wait() async {
    for await _ in stream { return }
  }
}

/// Values handed over from concurrent code, in the order they arrived.
actor Recorder<Value: Sendable> {
  private(set) var values: [Value] = []

  func append(_ value: Value) {
    values.append(value)
  }
}

/// Counts calls from synchronous or concurrent code.
final class CallCounter: Sendable {
  private let count = Mutex(0)

  var value: Int { count.withLock { $0 } }

  func increment() {
    count.withLock { $0 += 1 }
  }
}
