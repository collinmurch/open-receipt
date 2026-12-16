import Testing

@testable import open_receipt

struct FreeReadStoreTests {
  @Test func mergedStoreLoadsEveryStore() {
    let store = FreeReadStore.merged([.memory(["a"]), .memory(["b"])])

    #expect(store.load() == ["a", "b"])
  }

  @Test func mergedStoreSavesToEveryStore() {
    let device = FreeReadStore.memory()
    let iCloud = FreeReadStore.memory()

    FreeReadStore.merged([device, iCloud]).save(["a"])

    #expect(device.load() == ["a"])
    #expect(iCloud.load() == ["a"])
  }

  @Test func mergedStoreKeepsReadsWhenOneStoreIsCleared() {
    let device = FreeReadStore.memory(["a"])
    let iCloud = FreeReadStore.memory(["a"])
    let store = FreeReadStore.merged([device, iCloud])

    device.save([])

    #expect(store.load() == ["a"])
  }
}
