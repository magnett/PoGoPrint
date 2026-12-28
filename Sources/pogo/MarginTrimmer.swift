import CoreGraphics

/// Removes the white bars an app adds when a photo's shape does not match the paper.
enum MarginTrimmer {
    /// Larger bars mean that filling the sheet would cut away too much of the photo.
    private static let maxBar = 0.12
    private static let white: UInt8 = 250

    /// The image without its bars, or nil when it has none, or looks like a document with margins all round.
    static func trim(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)

        func isWhite(_ x: Int, _ y: Int) -> Bool {
            let i = (y * width + x) * 4
            return pixels[i] >= white && pixels[i + 1] >= white && pixels[i + 2] >= white
        }
        func rowIsWhite(_ y: Int) -> Bool { (0..<width).allSatisfy { isWhite($0, y) } }
        func columnIsWhite(_ x: Int) -> Bool { (0..<height).allSatisfy { isWhite(x, $0) } }
        /// Apps centre the photo, so a bar is what both sides share. The rest may be a white sky.
        func bar(_ length: Int, _ lineIsWhite: (Int) -> Bool) -> Int {
            (0..<length / 2).first { !lineIsWhite($0) || !lineIsWhite(length - 1 - $0) } ?? length / 2
        }

        let vertical = bar(height, rowIsWhite), horizontal = bar(width, columnIsWhite)
        // Cut 1% more, so the blended edge between the bar and the photo does not leave a pale line.
        let extraY = max(2, height / 100), extraX = max(2, width / 100)
        if horizontal <= 1, vertical > 1, Double(vertical) <= Double(height) * maxBar {
            return image.cropping(to: CGRect(x: 0, y: vertical + extraY, width: width, height: height - 2 * (vertical + extraY)))
        }
        if vertical <= 1, horizontal > 1, Double(horizontal) <= Double(width) * maxBar {
            return image.cropping(to: CGRect(x: horizontal + extraX, y: 0, width: width - 2 * (horizontal + extraX), height: height))
        }
        return nil
    }
}
