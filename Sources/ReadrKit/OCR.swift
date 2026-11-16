import CoreGraphics
import Foundation
import Vision

/// A recognized word. `box` is in Vision's normalized image space: 0...1, origin bottom-left.
public struct OCRWord: Sendable, Equatable {
    public let text: String
    public let box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// A recognized line of text. `box` is in Vision's normalized image space: 0...1, origin
/// bottom-left. `words` is filled only when `OCR.recognize(_:words:)` was asked for it.
public struct OCRLine: Sendable, Equatable {
    public let text: String
    public let box: CGRect
    public let words: [OCRWord]

    public init(text: String, box: CGRect, words: [OCRWord] = []) {
        self.text = text
        self.box = box
        self.words = words
    }
}

/// On-device text recognition (Vision). Synchronous and CPU-heavy: call it off the main thread.
public enum OCR {
    /// Lines in Vision's reading order. `languages` nil means automatic detection.
    /// `fast` trades spelling accuracy for latency (roughly 400ms down to well under
    /// 100ms): use it when only the geometry matters, as the pacer does.
    public static func recognize(_ image: CGImage, words: Bool = false, fast: Bool = false,
                                 languages: [String]? = nil) -> [OCRLine] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = fast ? .fast : .accurate
        req.usesLanguageCorrection = !fast
        if let languages {
            req.recognitionLanguages = languages
        } else if !fast {
            req.automaticallyDetectsLanguage = true
        }
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        } catch {
            return []
        }
        return (req.results ?? []).compactMap { obs in
            guard let cand = obs.topCandidates(1).first else { return nil }
            let text = cand.string
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return OCRLine(text: text, box: obs.boundingBox, words: words ? wordBoxes(cand) : [])
        }
    }

    private static func wordBoxes(_ cand: VNRecognizedText) -> [OCRWord] {
        let s = cand.string
        var out: [OCRWord] = []
        s.enumerateSubstrings(in: s.startIndex..<s.endIndex, options: .byWords) { word, range, _, _ in
            guard let word, let box = try? cand.boundingBox(for: range)?.boundingBox else { return }
            out.append(OCRWord(text: word, box: box))
        }
        return out
    }
}
