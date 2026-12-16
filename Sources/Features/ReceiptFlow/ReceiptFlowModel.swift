import ReceiptKit
import SplitKit
import SwiftUI

/// One receipt from the moment it's opened: stored, read, reviewed, and saved as it changes.
@Observable
final class ReceiptFlowModel {
  enum Phase {
    case creating(UUID)
    case loading(UUID)
    case storing(ReceiptScan)
    case preparingRead(UUID)
    case recognizing(ReceiptRecognition)
    case reviewing(ReceiptEditor)
    case rescanning(ReceiptDraft)
    indirect case failed(Failure)
  }

  private(set) var phase: Phase {
    didSet {
      if let feedback = Self.feedback(from: oldValue, to: phase) { haptic.play(feedback) }
    }
  }
  /// What a person feels as the phase changes: a read finishing, or failing.
  private(set) var haptic = HapticEvent()
  /// The receipt's stored pages.
  private(set) var pages: [ReceiptDocument.Page] = []
  /// Whether the receipt's values predate its pages.
  private(set) var needsRescan = false
  private(set) var backgroundStyle: ReceiptBackgroundStyle?
  private(set) var saveErrorDescription: String?
  /// Whether the review opens ready to edit, for a receipt whose values are entered by hand.
  @ObservationIgnored private(set) var startsInEditing = false
  /// The receipt as last stored, which a save that would change nothing is compared against.
  /// Saves replace it without redrawing the receipt.
  @ObservationIgnored private(set) var document: ReceiptDocument?
  let receiptID: UUID
  private let services: AppServices
  private let recognitions: ReceiptRecognitionCenter

  init(input: ReceiptFlowInput, services: AppServices, recognitions: ReceiptRecognitionCenter) {
    self.services = services
    self.recognitions = recognitions
    receiptID = input.id
    backgroundStyle = input.backgroundStyle
    switch input.source {
    case .create:
      phase = .creating(input.id)
    case .storedReceipt:
      phase = .loading(input.id)
    case .recognition(let recognition):
      phase = .recognizing(recognition)
    case .unreadScan(let scan):
      phase = .storing(scan)
    }
    if let document = input.preloadedDocument, document.id == input.id {
      open(document, startsInEditing: input.startsInEditing)
    }
  }

  /// The work the current phase needs done, which restarts whenever it changes.
  enum Work: Hashable {
    case create(UUID)
    case load(UUID)
    case store(UUID)
    case read(UUID)
    case recognize(ObjectIdentifier)
    case rescan(UUID)
  }

  var workID: Work? {
    switch phase {
    case .creating(let id): .create(id)
    case .loading(let id): .load(id)
    case .storing(let scan): .store(scan.id)
    case .preparingRead(let id): .read(id)
    case .recognizing(let recognition): .recognize(ObjectIdentifier(recognition))
    case .rescanning(let draft): .rescan(draft.id)
    case .reviewing, .failed: nil
    }
  }

  var failure: Failure? {
    guard case .failed(let failure) = phase else { return nil }
    return failure
  }

  /// The receipt being reviewed, when it is.
  var editor: ReceiptEditor? {
    guard case .reviewing(let editor) = phase else { return nil }
    return editor
  }

  func addPages(_ pages: [ReceiptPage]) async throws {
    guard case .reviewing = phase else { return }
    adoptScan(from: try await storage.addPages(receiptID, pages))
  }

  func deletePage(_ pageID: ReceiptDocument.Page.ID) async throws {
    guard case .reviewing = phase else { return }
    adoptScan(from: try await storage.deletePage(receiptID, pageID))
  }

  func reorderPages(_ pageIDs: [ReceiptDocument.Page.ID]) async throws {
    guard case .reviewing = phase else { return }
    adoptScan(from: try await storage.reorderPages(receiptID, pageIDs))
  }

  func rescan() {
    guard case .reviewing(let editor) = phase, needsRescan else { return }
    phase = .rescanning(editor.draft)
  }

  /// Does the work the current phase needs, which `workID` names.
  func performWork() async {
    switch phase {
    case .creating(let id):
      await createBlank(id: id)
    case .loading(let id):
      await load(id: id)
    case .storing(let scan):
      await storeUnread(scan)
    case .preparingRead(let id):
      await prepareRead(id: id)
    case .recognizing(let recognition):
      await finish(recognition)
    case .rescanning(let draft):
      await prepareRescan(of: draft)
    case .reviewing, .failed:
      break
    }
  }

  func retry() {
    guard case .failed(let failure) = phase, let retry = failure.retry else { return }
    if case .recognizing(let recognition) = retry {
      phase = .recognizing(recognitions.retry(recognition))
    } else {
      phase = retry
    }
  }

  /// Follows a read of this receipt that started elsewhere, such as a read deferred until the
  /// reading limit reset.
  func joinActiveRecognition() {
    guard case .failed = phase else { return }
    joinActiveRecognition(of: receiptID)
  }

  /// Follows the read of `id` under way, if there is one, returning whether there was.
  @discardableResult
  private func joinActiveRecognition(of id: UUID) -> Bool {
    guard let active = recognitions.recognition(for: id) else { return false }
    phase = .recognizing(active)
    return true
  }

  /// Keeps a scan that couldn't be read and opens it for entering values by hand. A failed rescan
  /// returns to the values that were already stored.
  func enterManually() async {
    guard case .failed(let failure) = phase, failure.allowsManualEntry else { return }
    await openForManualEntry(retry: failure.retry)
  }

  /// Stops the read in progress and opens the receipt for entering values by hand. A stopped
  /// rescan returns to the values that were already stored.
  func stopReadingAndEnterManually() async {
    guard case .recognizing(let recognition) = phase else { return }
    let retry: Phase = recognition.isRescan ? .loading(receiptID) : .preparingRead(receiptID)
    await recognitions.cancel(recognition)
    await openForManualEntry(retry: retry)
  }

  private func openForManualEntry(retry: Phase?) async {
    let workID = workID
    await attempt(retry: retry, allowsManualEntry: true) {
      var document = try await storage.load(receiptID)
      let isUnread = document.recognition.status != .succeeded
      if isUnread {
        let preferences = ReceiptPreferences.current()
        let draft = ReceiptDraft(
          receipt: ParsedReceipt(currency: preferences.currency),
          id: document.id,
          owner: await services.owner(),
          backgroundStyle: document.presentation.backgroundStyle,
          preferences: preferences)
        document = document.updating(from: draft)
        try await storage.save(document)
      }
      guard self.workID == workID else { return }
      try review(document, startsInEditing: isUnread)
    }
  }

  /// Saves the receipt shortly after it changes, unless it changes again first.
  func autosave() async {
    do {
      try await Task.sleep(for: .milliseconds(300))
      try await saveNow()
    } catch is CancellationError {
      return
    } catch {
      saveErrorDescription = error.localizedDescription
    }
  }

  /// Saves the receipt being reviewed, unless saving it would change nothing.
  private func saveNow() async throws {
    guard case .reviewing(let editor) = phase, let document,
      document.updating(from: editor.draft, at: document.updatedAt) != document
    else { return }
    let snapshot = document.updating(from: editor.draft)
    try await storage.save(snapshot)
    guard self.editor === editor else { return }
    self.document = snapshot
    clearSaveError()
  }

  /// Saves the receipt now, returning whether it's saved.
  @discardableResult
  func flush() async -> Bool {
    do {
      try await saveNow()
      return true
    } catch {
      saveErrorDescription = error.localizedDescription
      return false
    }
  }

  func clearSaveError() {
    guard saveErrorDescription != nil else { return }
    saveErrorDescription = nil
  }

  private func adoptScan(from updated: ReceiptDocument) {
    guard case .reviewing = phase, var document, document.id == updated.id else { return }
    document.scan = updated.scan
    self.document = document
    updatePages(from: document)
  }

  /// Opens `document` for review. What's stored is kept as the draft would save it, so a receipt
  /// opened and left unchanged isn't saved again.
  private func review(_ document: ReceiptDocument, startsInEditing: Bool = false) throws {
    let draft = try ReceiptDraft(document: document, preferences: .current())
    self.startsInEditing = startsInEditing
    self.document = document.updating(from: draft, at: document.updatedAt)
    if backgroundStyle != draft.backgroundStyle {
      backgroundStyle = draft.backgroundStyle
    }
    updatePages(from: document)
    phase = .reviewing(ReceiptEditor(draft))
  }

  private func updatePages(from document: ReceiptDocument) {
    if pages != document.scan.pages { pages = document.scan.pages }
    if needsRescan != document.needsRescan { needsRescan = document.needsRescan }
  }

  private func finish(_ recognition: ReceiptRecognition) async {
    let outcome = await recognition.outcome
    guard !Task.isCancelled else { return }
    switch outcome {
    case .cancelled:
      return
    case .needsUnlock where recognition.isRescan:
      phase = .failed(.rescanNotRead(retry: .recognizing(recognition)))
    case .needsUnlock:
      // The scan was stored unread, so it opens the way any unread receipt does.
      guard let document = recognition.document else { return }
      phase = .failed(.unread(document))
    case .recognized(let document):
      await attempt(retry: .loading(document.id)) { try review(document) }
    case .failed(let message, let isRetryable) where recognition.isRescan:
      phase = .failed(
        .rescanFailed(message, retry: isRetryable ? .recognizing(recognition) : nil))
    case .failed(let message, let isRetryable):
      phase = .failed(
        .readFailed(
          message,
          retry: isRetryable ? .recognizing(recognition) : nil,
          isDeferred: recognition.document?.recognition.deferredUntil != nil))
    }
  }

  private func prepareRescan(of draft: ReceiptDraft) async {
    await attempt(retry: .loading(receiptID)) {
      let snapshot = try await storage.load(receiptID).updating(from: draft)
      try await storage.save(snapshot)
      phase = .recognizing(try await recognitions.read(snapshot))
    }
  }

  private func createBlank(id: UUID) async {
    await attempt(retry: .creating(id)) {
      let document = try await storage.createBlank(id, backgroundStyle ?? .random())
      let owner = await services.owner()
      try Task.checkCancellation()
      try review(document, startsInEditing: true)
      if let owner { editor?.draft.setOwner(owner) }
    }
  }

  private func storeUnread(_ scan: ReceiptScan) async {
    await attempt(retry: .storing(scan)) {
      let document = try await storage.create(scan, backgroundStyle ?? .random())
      try Task.checkCancellation()
      open(document)
    }
  }

  private func load(id: UUID) async {
    if joinActiveRecognition(of: id) { return }
    await attempt(retry: .loading(id)) {
      let document = try await storage.load(id)
      try Task.checkCancellation()
      open(document)
    }
  }

  /// Shows a loaded receipt: its review when it was read, or its unread state.
  private func open(_ document: ReceiptDocument, startsInEditing: Bool = false) {
    backgroundStyle = document.presentation.backgroundStyle
    guard document.recognition.status == .succeeded else {
      phase = .failed(.unread(document))
      return
    }
    do {
      try review(document, startsInEditing: startsInEditing)
    } catch {
      phase = .failed(Failure(description: error.localizedDescription, retry: nil))
    }
  }

  private func prepareRead(id: UUID) async {
    if joinActiveRecognition(of: id) { return }
    await attempt(retry: .preparingRead(id), allowsManualEntry: true) {
      phase = .recognizing(try await recognitions.read(storage.load(id)))
    }
  }

  /// Runs `work`, failing in a way that offers `retry` if it throws. Work cancelled because the
  /// phase moved on ends quietly.
  private func attempt(
    retry: Phase?, allowsManualEntry: Bool = false, _ work: () async throws -> Void
  ) async {
    do {
      try await work()
    } catch is CancellationError {
      return
    } catch {
      phase = .failed(
        Failure(
          description: error.localizedDescription,
          retry: retry,
          allowsManualEntry: allowsManualEntry))
    }
  }

  private var storage: ReceiptStorageClient { services.receipts }

  /// The feedback for moving from `old` to `new`: a read finishing, or anything failing. A read
  /// that stops at the reading limit waits rather than fails.
  private static func feedback(from old: Phase, to new: Phase) -> SensoryFeedback? {
    switch (old, new) {
    case (.recognizing, .reviewing): .success
    case (.failed, .failed): nil
    case (.recognizing, .failed(let failure)): failure.isError ? .error : .warning
    case (_, .failed(let failure)): failure.isError ? .error : nil
    default: nil
    }
  }
}
