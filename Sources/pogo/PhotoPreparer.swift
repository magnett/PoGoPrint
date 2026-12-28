import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PogoError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Turns any photo or PDF page into the small baseline JPEG the PoGo is expected to accept.
enum PhotoPreparer {
    enum Scaling { case fill, fit }

    static let width = 600
    static let height = 900
    /// A 330 KB JPEG is known to print, so stay below that.
    static let maxBytes = 300_000

    /// One JPEG per sheet of paper. `scaling` nil means: crop photos, never crop documents.
    static func prepare(_ url: URL, scaling: Scaling? = nil) throws -> [Data] {
        let data = try Data(contentsOf: url)
        if data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil {
            return try preparePDF(data, scaling: scaling ?? .fit)
        }
        if RasterDecoder.canDecode(data) {
            return try RasterDecoder.decode(data).map { page in
                if scaling == nil, let photo = MarginTrimmer.trim(page) {
                    return try prepareImage(photo, scaling: .fill)
                }
                return try prepareImage(page, scaling: scaling ?? .fit)
            }
        }
        return [try prepareImage(data, name: url.lastPathComponent, scaling: scaling ?? .fill)]
    }

    private static func prepareImage(_ data: Data, name: String, scaling: Scaling) throws -> Data {
        // The thumbnail API applies the EXIF orientation. The size leaves room for wide crops.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4000,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw PogoError("\(name) is not a readable image or PDF") }

        return try prepareImage(image, scaling: scaling)
    }

    private static func prepareImage(_ image: CGImage, scaling: Scaling) throws -> Data {
        let size = CGSize(width: image.width, height: image.height)
        return try render(size: size, scaling: scaling) { context in
            context.draw(image, in: CGRect(origin: .zero, size: size))
        }
    }

    private static func preparePDF(_ data: Data, scaling: Scaling) throws -> [Data] {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider), document.numberOfPages > 0
        else { throw PogoError("The PDF could not be read") }

        return try (1...document.numberOfPages).map { number in
            guard let page = document.page(at: number) else { throw PogoError("PDF page \(number) is missing") }
            let box = page.getBoxRect(.cropBox)
            let turned = page.rotationAngle % 180 != 0
            let size = turned ? CGSize(width: box.height, height: box.width) : box.size
            return try render(size: size, scaling: scaling) { context in
                context.concatenate(page.getDrawingTransform(
                    .cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
                context.drawPDFPage(page)
            }
        }
    }

    /// Draws content of `size` centred on the sheet, turning landscape content to portrait.
    private static func render(size: CGSize, scaling: Scaling, draw: (CGContext) -> Void) throws -> Data {
        guard size.width > 0, size.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PogoError("The image could not be drawn") }

        let sheet = CGSize(width: width, height: height)
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: sheet))

        let landscape = size.width > size.height
        let upright = landscape ? CGSize(width: size.height, height: size.width) : size
        let ratios = [sheet.width / upright.width, sheet.height / upright.height]
        let scale = scaling == .fill ? ratios.max()! : ratios.min()!

        context.translateBy(x: sheet.width / 2, y: sheet.height / 2)
        if landscape { context.rotate(by: .pi / 2) }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -size.width / 2, y: -size.height / 2)
        draw(context)

        guard let result = context.makeImage() else { throw PogoError("The image could not be drawn") }
        return try encode(result)
    }

    /// Baseline JPEG, lowering the quality until it fits in `maxBytes`.
    private static func encode(_ image: CGImage) throws -> Data {
        for quality in stride(from: 0.92, through: 0.3, by: -0.08) {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                output, UTType.jpeg.identifier as CFString, 1, nil) else { break }
            CGImageDestinationAddImage(destination, image, [
                kCGImageDestinationLossyCompressionQuality: quality,
                kCGImagePropertyJFIFDictionary: [kCGImagePropertyJFIFIsProgressive: false],
            ] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { break }
            if output.length <= maxBytes { return output as Data }
        }
        throw PogoError("The image could not be compressed below \(maxBytes / 1000) KB")
    }
}
