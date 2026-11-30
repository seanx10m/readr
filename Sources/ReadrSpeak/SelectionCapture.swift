import AppKit
import Carbon
import ReadrKit

/// Reads the text selected in the frontmost app.
///
/// First asks the Accessibility API, which is exact and has no side effects. Many apps
/// (Chrome, Electron apps like Slack, most web content) do not report a selection
/// that way, so the fallback sends Cmd+C, reads the pasteboard and puts the user's
/// previous clipboard back. Both paths need `Permission.accessibility`.
@MainActor
enum SelectionCapture {
    struct Selection {
        let text: String
        /// Screen bounds of the selected range (global points, y down), when the app reports them.
        let bounds: CGRect?
        /// For AX selections: where the selection starts in the element's text, and the
        /// element, so word rects can be asked for. Nil for the Cmd+C fallback.
        var axStart: Int? = nil
        var provider: WordBoundsProvider? = nil
    }

    /// The selected text, or nil when nothing is selected.
    static func read() async -> Selection? {
        if let el = AXText.focusedElement(), let text = AXText.selectedText(in: el),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var sel = Selection(text: text, bounds: selectionBounds(in: el))
            // Word geometry only when the reported range matches the text (UTF-16 length).
            if let range: AXValue = AXText.attribute(el, kAXSelectedTextRangeAttribute), let r = cfRange(range),
               r.length == text.utf16.count, r.location >= 0 {
                sel.axStart = r.location
                sel.provider = AXElementBounds(el)
            }
            return sel
        }
        return await copyViaPasteboard().map { Selection(text: $0, bounds: nil) }
    }

    private static func cfRange(_ v: AXValue) -> CFRange? {
        var r = CFRange()
        return AXValueGetValue(v, .cfRange, &r) ? r : nil
    }

    private static func selectionBounds(in el: AXUIElement) -> CGRect? {
        guard let range: AXValue = AXText.attribute(el, kAXSelectedTextRangeAttribute),
              let value: AXValue = AXText.parameterized(el, kAXBoundsForRangeParameterizedAttribute, range),
              let rect = AXText.rect(value), rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    private static func copyViaPasteboard() async -> String? {
        // The hotkey's own modifiers (Cmd+Shift) may still be held. A synthetic Cmd+C
        // sent now could arrive as Cmd+Shift+C, which many apps bind to something else.
        await waitForModifierRelease(timeout: 0.6)

        let pb = NSPasteboard.general
        let saved = snapshot(pb)
        let before = pb.changeCount
        postCommandC()

        let deadline = Date().addingTimeInterval(0.5)
        while pb.changeCount == before, Date() < deadline {
            try? await Task.sleep(nanoseconds: 15_000_000)
        }
        guard pb.changeCount != before else { return nil }  // nothing selected: the app copied nothing
        let text = pb.string(forType: .string)
        restore(pb, saved)
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private static func waitForModifierRelease(timeout: TimeInterval) async {
        let mods: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        let deadline = Date().addingTimeInterval(timeout)
        while !CGEventSource.flagsState(.combinedSessionState).intersection(mods).isEmpty, Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private static func postCommandC() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_C)
        for isDown in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: isDown)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }

    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

    private static func snapshot(_ pb: NSPasteboard) -> Snapshot {
        (pb.pasteboardItems ?? []).map { item in
            var entry: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { entry[type] = item.data(forType: type) }
            return entry
        }
    }

    private static func restore(_ pb: NSPasteboard, _ saved: Snapshot) {
        pb.clearContents()
        let items = saved.map { entry -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pb.writeObjects(items) }
    }
}
