import Foundation
import Testing

@testable import open_receipt

@MainActor
struct ContactPhotosTests {
  @Test func loadedPhotoIsKept() async {
    let photos = ContactPhotos(client: makeClient { _ in Data([1, 2, 3]) })

    await photos.load("1")

    #expect(photos["1"] == Data([1, 2, 3]))
  }

  @Test func photoIsFetchedOnce() async {
    let fetches = CallCounter()
    let photos = ContactPhotos(
      client: makeClient { _ in
        fetches.increment()
        return nil
      })

    await photos.load("1")
    await photos.load("1")

    let count = fetches.value
    #expect(count == 1)
  }

  @Test func failedFetchIsTriedAgain() async {
    let fetches = CallCounter()
    let photos = ContactPhotos(
      client: makeClient { _ in
        fetches.increment()
        throw TestError.failed
      })

    await photos.load("1")
    await photos.load("1")

    let count = fetches.value
    #expect(count == 2)
  }

  @Test func photoIsNotFetchedWithoutContactsAccess() async {
    let fetches = CallCounter()
    let photos = ContactPhotos(
      client: makeClient(status: .denied) { _ in
        fetches.increment()
        return Data([1])
      })

    await photos.load("1")

    let count = fetches.value
    #expect(count == 0)
    #expect(photos["1"] == nil)
  }

  @Test func missingIdentifierHasNoPhoto() {
    let photos = ContactPhotos(client: makeClient { _ in Data([1]) })

    #expect(photos[nil] == nil)
  }

  private func makeClient(
    status: ContactAuthorization = .authorized,
    fetchAvatar: @escaping @Sendable (String) async throws -> Data?
  ) -> ContactClient {
    var client = ContactClient.stub(status: status)
    client.fetchAvatar = fetchAvatar
    return client
  }
}
