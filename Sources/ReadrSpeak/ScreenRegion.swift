import AppKit
import ReadrKit

/// Lets the user drag a box over the screen, then reads the text inside it with
/// on-device OCR. Every word comes back with its rect on screen, so the read-along
/// underline can follow the spoken word under the real text. Nothing touches the
/// clipboard.
@MainActor
enum ScreenRegion {
    enum Result: Equatable {
        case text(String, words: [ReadAlong.Word], region: CGRect)
        case cancelled
        case noText
        case notAllowed
    }

    static func capture() async -> Result {
        guard let picked = await RegionPicker.pick() else { return .cancelled }
        return await read(picked)
    }

    /// Reads a known region (global points, y down) without the picker.
    static func read(_ region: CGRect) async -> Result {
        let grab: (image: CGImage, rect: CGRect)
        do {
            grab = try await ScreenGrab.capture(globalRect: region)
        } catch {
            return Permissions.isGranted(.screenRecording) ? .noText : .notAllowed
        }
        let image = grab.image
        let flow = await Task.detached(priority: .userInitiated) {
            // Vision's document request (macOS 26+) reads columns and paragraphs in order;
            // the classic line request covers older systems and any failure.
            if let paragraphs = await OCR.recognizeParagraphs(image) {
                let flow = TextFlow.proseWithWords(fromParagraphs: paragraphs)
                if !flow.text.isEmpty { return flow }
            }
            return TextFlow.proseWithWords(from: OCR.recognize(image, words: true))
        }.value
        guard !flow.text.isEmpty else { return .noText }
        // Map OCR boxes against the rect actually captured (clipped to its display).
        let words = flow.words.map {
            ReadAlong.Word(text: $0.text, range: $0.range, screenRect: TextFlow.screenRect(of: $0.box, in: grab.rect))
        }
        return .text(flow.text, words: words, region: grab.rect)
    }
}
