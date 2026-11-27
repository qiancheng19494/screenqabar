import Foundation
import AppKit
import Vision

enum OCRFailure: LocalizedError {
    case imageUnreadable(String)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .imageUnreadable(let path): return "无法读取图片：\(path)"
        case .emptyResult: return "图片里没有识别到文字"
        }
    }
}

/// On-device OCR with Apple Vision.
enum ScreenOCR {
    static func recognize(imageAt path: String) throws -> String {
        guard let image = NSImage(contentsOfFile: path) else {
            throw OCRFailure.imageUnreadable(path)
        }
        var proposedRect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            throw OCRFailure.imageUnreadable(path)
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let lines: [String] = (request.results ?? [])
            .sorted { lhs, rhs in
                let dy = lhs.boundingBox.maxY - rhs.boundingBox.maxY
                if abs(dy) > 0.012 { return dy > 0 }
                return lhs.boundingBox.minX < rhs.boundingBox.minX
            }
            .compactMap { $0.topCandidates(1).first?.string }

        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw OCRFailure.emptyResult }
        return text
    }
}
