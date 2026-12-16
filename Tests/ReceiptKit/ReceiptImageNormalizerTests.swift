import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import ReceiptKit

struct ReceiptImageNormalizerTests {
  @Test(
    arguments: [
      .upMirrored, .down, .downMirrored, .left, .leftMirrored, .right, .rightMirrored,
    ] as [CGImagePropertyOrientation])
  func normalizesAsImageIODoes(_ orientation: CGImagePropertyOrientation) throws {
    let image = try makeImage()

    let normalized = try #require(
      ReceiptImageNormalizer.normalized(image, orientation: orientation))

    let expected = try imageIONormalized(image, orientation: orientation)
    #expect(normalized.width == expected.width)
    #expect(normalized.height == expected.height)
    #expect(try rgbaData(normalized) == rgbaData(expected))
  }

  @Test(arguments: [.left, .leftMirrored, .right, .rightMirrored] as [CGImagePropertyOrientation])
  func quarterTurnSwapsDimensions(_ orientation: CGImagePropertyOrientation) throws {
    let image = try makeImage()

    let normalized = try #require(
      ReceiptImageNormalizer.normalized(image, orientation: orientation))

    #expect(normalized.width == image.height)
    #expect(normalized.height == image.width)
  }

  @Test func upOrientationReturnsOriginalImage() throws {
    let image = try makeImage()
    let normalized = try #require(ReceiptImageNormalizer.normalized(image, orientation: .up))

    #expect(normalized === image)
  }

  @Test func downscaleLimitsLongestSide() throws {
    let image = try makeImage(width: 300, height: 1200)

    let scaled = try #require(ReceiptImageNormalizer.downscaled(image, maxPixelDimension: 600))

    #expect(scaled.width == 150)
    #expect(scaled.height == 600)
  }

  @Test func downscaleKeepsImageThatFits() throws {
    let image = try makeImage(width: 300, height: 400)

    let scaled = try #require(ReceiptImageNormalizer.downscaled(image, maxPixelDimension: 600))

    #expect(scaled === image)
  }

  private func makeImage() throws -> CGImage {
    let pixels: [UInt8] = [
      255, 0, 0, 255,
      0, 255, 0, 255,
      0, 0, 255, 255,
      0, 255, 255, 255,
      255, 0, 255, 255,
      255, 255, 0, 255,
    ]
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    return try #require(
      CGImage(
        width: 3,
        height: 2,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: 12,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent))
  }

  private func imageIONormalized(
    _ image: CGImage,
    orientation: CGImagePropertyOrientation
  ) throws -> CGImage {
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, "public.tiff" as CFString, 1, nil))
    CGImageDestinationAddImage(
      destination,
      image,
      [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))

    let source = try #require(CGImageSourceCreateWithData(data, nil))
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: max(image.width, image.height),
      ] as CFDictionary
    return try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, options))
  }

  private func rgbaData(_ image: CGImage) throws -> Data {
    var data = Data(count: image.width * image.height * 4)
    try data.withUnsafeMutableBytes { bytes in
      let context = try #require(
        CGContext(
          data: bytes.baseAddress,
          width: image.width,
          height: image.height,
          bitsPerComponent: 8,
          bytesPerRow: image.width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.interpolationQuality = .none
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return data
  }

  private func makeImage(width: Int, height: Int) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
  }
}
