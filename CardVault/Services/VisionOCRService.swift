import Foundation
import ImageIO
import UIKit
import Vision

enum VisionOCRError: Error, LocalizedError {
    case invalidImage

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "无法读取图片内容"
        }
    }
}

final class VisionOCRService {
    static func recognizeTextBlocks(from image: UIImage) async throws -> [OCRTextBlock] {
        guard let cgImage = image.cgImage else {
            throw VisionOCRError.invalidImage
        }

        let orientation = cgImagePropertyOrientation(from: image.imageOrientation)

        return try await withCheckedThrowingContinuation { continuation in
            var hasResumed = false
            let resumeOnce: (Result<[OCRTextBlock], Error>) -> Void = { result in
                guard !hasResumed else { return }
                hasResumed = true
                continuation.resume(with: result)
            }

            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    resumeOnce(.failure(error))
                    return
                }
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let blocks: [OCRTextBlock] = observations.compactMap { obs in
                    guard let candidate = obs.topCandidates(1).first else { return nil }
                    // Note: Apple Vision often returns confidence ~0.3 for valid Chinese text,
                    // so never threshold Chinese blocks above 0.1.
                    let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, containsMeaningfulCharacter(text) else { return nil }
                    return OCRTextBlock(
                        text: text,
                        minX: Double(obs.boundingBox.minX),
                        midY: Double(obs.boundingBox.midY)
                    )
                }
                resumeOnce(.success(blocks))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    resumeOnce(.failure(error))
                }
            }
        }
    }

    private static func containsMeaningfulCharacter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.alphanumerics.contains(scalar) || (0x4E00...0x9FFF).contains(scalar.value)
        }
    }

    private static func cgImagePropertyOrientation(from uiOrientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch uiOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
