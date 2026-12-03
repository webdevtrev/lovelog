import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A photo ready to upload: re-encoded, so no location or camera metadata leaves the phone.
struct ProcessedPhoto: Equatable, Sendable {
    var data: Data
    var width: Int
    var height: Int
}

enum PhotoProcessor {
    static let maxPixel = 2000
    static let quality = 0.75

    /// ImageIO downsample to at most 2000 px on the long edge (upright), then JPEG 0.75 with no metadata.
    /// Runs off the main actor. nil if the data isn't a readable image.
    @concurrent static func process(_ original: Data) async -> ProcessedPhoto? { encode(original) }

    static func encode(_ original: Data) -> ProcessedPhoto? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(original as CFData, sourceOptions) else { return nil }
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return ProcessedPhoto(data: output as Data, width: image.width, height: image.height)
    }

    /// `<author_id>/<review_id>/<uuid>.jpg`, the folder the storage rules allow.
    static func path(author: UUID, review: UUID, file: UUID = UUID()) -> String {
        "\(author.uuidString.lowercased())/\(review.uuidString.lowercased())/\(file.uuidString.lowercased()).jpg"
    }
}
