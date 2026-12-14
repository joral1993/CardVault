import Foundation
import UIKit

final class CardFaceStorage {
    static let shared = CardFaceStorage()

    private let directoryURL: URL
    private let maxBytes = 500 * 1024

    init(baseDirectory: URL? = nil) {
        let docs = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.directoryURL = docs.appendingPathComponent("CardFaces", isDirectory: true)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    func saveCroppedImage(_ image: UIImage, for cardId: UUID) throws -> String {
        let cropped = cropToCardAspect(image)
        let data = compressJPEG(cropped, maxBytes: maxBytes)
        let filename = "\(cardId.uuidString).jpg"
        let url = directoryURL.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return filename
    }

    func saveRawImageData(_ data: Data, filename: String) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let url = directoryURL.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
    }

    func loadImage(filename: String?) -> UIImage? {
        guard let filename, !filename.isEmpty else { return nil }
        let url = directoryURL.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func loadImageData(filename: String?) -> Data? {
        guard let filename, !filename.isEmpty else { return nil }
        let url = directoryURL.appendingPathComponent(filename)
        return try? Data(contentsOf: url)
    }

    func deleteImage(filename: String?) {
        guard let filename, !filename.isEmpty else { return }
        let url = directoryURL.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
    }

    private func cropToCardAspect(_ image: UIImage) -> UIImage {
        let targetAspect = BankPresets.cardAspectRatio
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }

        let currentAspect = size.width / size.height
        let cropSize: CGSize
        if currentAspect > targetAspect {
            cropSize = CGSize(width: size.height * targetAspect, height: size.height)
        } else {
            cropSize = CGSize(width: size.width, height: size.width / targetAspect)
        }

        let maxWidth: CGFloat = 1000
        let scale = min(1.0, maxWidth / cropSize.width)
        let outputSize = CGSize(width: cropSize.width * scale, height: cropSize.height * scale)

        let drawOrigin = CGPoint(
            x: -(size.width - cropSize.width) / 2.0 * scale,
            y: -(size.height - cropSize.height) / 2.0 * scale
        )
        let drawSize = CGSize(width: size.width * scale, height: size.height * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: outputSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }
    }

    private func compressJPEG(_ image: UIImage, maxBytes: Int) -> Data {
        var quality: CGFloat = 0.85
        var data = image.jpegData(compressionQuality: quality) ?? Data()
        while data.count > maxBytes && quality > 0.25 {
            quality -= 0.1
            data = image.jpegData(compressionQuality: quality) ?? data
        }
        return data
    }
}
