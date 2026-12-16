import Foundation

nonisolated extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
  /// An item's quantity to at most three decimal places, as the item editor takes it, so a part
  /// of a split item reads "1.667" rather than every digit of the division.
  public static var quantity: Self {
    .number.precision(.fractionLength(0...3))
  }
}
