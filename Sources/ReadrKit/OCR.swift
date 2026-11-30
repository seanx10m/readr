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

/// A paragraph as Vision's document model groups it: lines in reading order, so a
/// multi-column page comes out column by column. Boxes are normalized, origin bottom-left.
public struct OCRParagraph: Sendable, Equatable {
    public let lines: [OCRLine]

    public init(lines: [OCRLine]) {
        self.lines = lines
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

    /// Paragraphs in true reading order, with per-word boxes, from Vision's document
    /// request (macOS 26+). Nil when the request is unavailable, fails, or finds nothing:
    /// callers then fall back to `recognize(_:words:)`.
    public static func recognizeParagraphs(_ image: CGImage) async -> [OCRParagraph]? {
        guard #available(macOS 26, *) else { return nil }
        return await documentParagraphs(image)
    }

    @available(macOS 26, *)
    private static func documentParagraphs(_ image: CGImage) async -> [OCRParagraph]? {
        var req = RecognizeDocumentsRequest()
        req.textRecognitionOptions.automaticallyDetectLanguage = true
        req.textRecognitionOptions.useLanguageCorrection = true
        req.barcodeDetectionOptions.enabled = false
        guard let observations = try? await req.perform(on: image) else { return nil }
        var out: [OCRParagraph] = []
        for obs in observations {
            let container = obs.document
            var texts = container.paragraphs
            if texts.isEmpty { texts = [container.text] }
            for para in texts {
                let lines: [OCRLine] = para.lines.compactMap { line in
                    guard let cand = line.topCandidates(1).first else { return nil }
                    guard !cand.string.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                    return OCRLine(text: cand.string, box: line.boundingBox.cgRect, words: wordBoxes(cand))
                }
                if !lines.isEmpty { out.append(OCRParagraph(lines: lines)) }
            }
        }
        return out.isEmpty ? nil : out
    }

    @available(macOS 26, *)
    private static func wordBoxes(_ cand: RecognizedText) -> [OCRWord] {
        let s = cand.string
        var out: [OCRWord] = []
        s.enumerateSubstrings(in: s.startIndex..<s.endIndex, options: .byWords) { word, range, _, _ in
            guard let word, let box = cand.boundingBox(for: range) else { return }
            out.append(OCRWord(text: word, box: box.boundingBox.cgRect))
        }
        return out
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
