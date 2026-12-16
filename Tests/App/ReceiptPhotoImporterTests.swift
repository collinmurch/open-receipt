import CoreGraphics
import Foundation
import ImageIO
import ReceiptKit
import Testing

@testable import open_receipt

struct ReceiptPhotoImporterTests {
  @Test func appliesImageMetadataOrientation() throws {
    let data = try makeImageData(orientation: .right)

    let page = try #require(ReceiptPhotoImporter.page(from: data))

    #expect(page.image.width == 1)
    #expect(page.image.height == 2)
    #expect(page.orientation == .up)
  }

  @Test func scalesLargePhotosDownToMaximumDimension() throws {
    let data = try makeImageData(orientation: .up, width: 100, height: 50)

    let page = try #require(ReceiptPhotoImporter.page(from: data, maximumPixelDimension: 20))

    #expect(page.image.width == 20)
    #expect(page.image.height == 10)
  }

  @Test func keepsPhotosWithinMaximumDimensionAtFullSize() throws {
    let data = try makeImageData(orientation: .up, width: 100, height: 50)

    let page = try #require(ReceiptPhotoImporter.page(from: data, maximumPixelDimension: 400))

    #expect(page.image.width == 100)
    #expect(page.image.height == 50)
  }

  @Test func rejectsUnreadableData() {
    #expect(ReceiptPhotoImporter.page(from: Data("not an image".utf8)) == nil)
  }

  private func makeImageData(
    orientation: CGImagePropertyOrientation,
    width: Int = 2,
    height: Int = 1
  ) throws -> Data {
    var pixels = Data()
    for index in 0..<(width * height) {
      pixels.append(contentsOf: index.isMultiple(of: 2) ? [255, 0, 0, 255] : [0, 0, 255, 255])
    }
    let provider = try #require(CGDataProvider(data: pixels as CFData))
    let image = try #require(
      CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent))
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, "public.tiff" as CFString, 1, nil))
    CGImageDestinationAddImage(
      destination,
      image,
      [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }
}
