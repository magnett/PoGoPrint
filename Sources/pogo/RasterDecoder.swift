import CoreGraphics
import Foundation

/// Decodes the two raster formats used by driverless printing: PWG Raster (macOS) and URF (iOS, macOS).
struct RasterDecoder {
    private static let pwgMagic = Data("RaS2".utf8)
    private static let urfMagic = Data("UNIRAST\0".utf8)
    private static let maxPages = 50

    private let bytes: [UInt8]
    private var position = 0

    static func canDecode(_ data: Data) -> Bool { data.starts(with: pwgMagic) || data.starts(with: urfMagic) }

    static func decode(_ data: Data) throws -> [CGImage] {
        var decoder = RasterDecoder(bytes: [UInt8](data))
        return try decoder.pages(isURF: data.starts(with: urfMagic))
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private mutating func pages(isURF: Bool) throws -> [CGImage] {
        position = isURF ? 12 : 4
        var images: [CGImage] = []
        while position < bytes.count {
            guard images.count < Self.maxPages else { throw PogoError("The print job has too many pages") }
            images.append(try page(isURF: isURF))
        }
        guard !images.isEmpty else { throw PogoError("The print job has no pages") }
        return images
    }

    private mutating func page(isURF: Bool) throws -> CGImage {
        let start = position
        let bitsPerPixel, width, height: Int
        let knownColor: Bool
        if isURF {
            bitsPerPixel = Int(try byte(at: start))
            let space = try byte(at: start + 1)
            knownColor = (bitsPerPixel == 24 && space == 1) || (bitsPerPixel == 8 && space == 0)
            width = try number(at: start + 12)
            height = try number(at: start + 16)
            position = start + 32
        } else {
            width = try number(at: start + 372)
            height = try number(at: start + 376)
            bitsPerPixel = try number(at: start + 388)
            let space = try number(at: start + 400)
            knownColor = (bitsPerPixel == 24 && space == 19) || (bitsPerPixel == 8 && space == 18)
            position = start + 1796
        }
        guard knownColor else { throw PogoError("Unsupported raster colour format") }
        guard (1...10_000).contains(width), (1...10_000).contains(height) else {
            throw PogoError("Unexpected raster size \(width)x\(height)")
        }

        let pixelSize = bitsPerPixel / 8
        let lineSize = width * pixelSize
        var pixels: [UInt8] = []
        pixels.reserveCapacity(lineSize * height)
        while pixels.count < lineSize * height {
            let repeats = Int(try next()) + 1
            let line = try self.line(size: lineSize, pixelSize: pixelSize, isURF: isURF)
            for _ in 0..<repeats where pixels.count < lineSize * height { pixels += line }
        }

        let space = CGColorSpace(name: pixelSize == 3 ? CGColorSpace.sRGB : CGColorSpace.genericGrayGamma2_2)
        guard let space, let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: bitsPerPixel,
                                  bytesPerRow: lineSize, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw PogoError("The raster page could not be read") }
        return image
    }

    /// One line of PackBits-style runs, counted in pixels.
    private mutating func line(size: Int, pixelSize: Int, isURF: Bool) throws -> [UInt8] {
        var line: [UInt8] = []
        line.reserveCapacity(size)
        while line.count < size {
            let code = Int(try next())
            if isURF && code == 128 {
                line += [UInt8](repeating: 255, count: size - line.count)
            } else if code < 128 {
                let pixel = try take(pixelSize)
                for _ in 0...code { line += pixel }
            } else {
                line += try take((257 - code) * pixelSize)
            }
        }
        guard line.count == size else { throw PogoError("The raster data is damaged") }
        return line
    }

    private mutating func next() throws -> UInt8 {
        defer { position += 1 }
        return try byte(at: position)
    }

    private mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
        guard position + count <= bytes.count else { throw PogoError("The raster data is cut short") }
        defer { position += count }
        return bytes[position..<(position + count)]
    }

    private func byte(at index: Int) throws -> UInt8 {
        guard index < bytes.count else { throw PogoError("The raster data is cut short") }
        return bytes[index]
    }

    private func number(at index: Int) throws -> Int {
        try (0..<4).reduce(0) { $0 << 8 | Int(try byte(at: index + $1)) }
    }
}
