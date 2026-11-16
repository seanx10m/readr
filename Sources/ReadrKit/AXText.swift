import ApplicationServices
import AppKit

/// Thin, typed helpers over the Accessibility (AX) API for reading text from other apps.
/// Every call needs `Permission.accessibility`; without it they return nil.
///
/// Points are global screen coordinates with a TOP-LEFT origin (the AX convention),
/// not AppKit's bottom-left.
public enum AXText {
    /// System-wide element with a short messaging timeout, so a hung app can't stall us.
    public static func systemWide() -> AXUIElement {
        let el = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(el, 0.25)
        return el
    }

    /// The UI element that has keyboard focus in the frontmost app.
    public static func focusedElement() -> AXUIElement? {
        attribute(systemWide(), kAXFocusedUIElementAttribute)
    }

    /// The selected text in `element` (default: the focused element).
    /// nil means the element can't report a selection; "" means it can and nothing is selected.
    public static func selectedText(in element: AXUIElement? = nil) -> String? {
        guard let el = element ?? focusedElement() else { return nil }
        return attribute(el, kAXSelectedTextAttribute)
    }

    /// The deepest element under a global top-left-origin point.
    public static func element(at point: CGPoint) -> AXUIElement? {
        var out: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide(), Float(point.x), Float(point.y), &out)
        return err == .success ? out : nil
    }

    /// Reads an attribute and casts it. nil on any AX error or type mismatch.
    public static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    /// Reads a parameterized attribute (e.g. `kAXBoundsForRangeParameterizedAttribute`) and casts it.
    public static func parameterized<T>(_ element: AXUIElement, _ name: String, _ parameter: CFTypeRef) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value) == .success
        else { return nil }
        return value as? T
    }

    /// Unwraps an AXValue holding a CGRect.
    public static func rect(_ value: AXValue) -> CGRect? {
        var r = CGRect.zero
        return AXValueGetValue(value, .cgRect, &r) ? r : nil
    }

    /// Wraps a CFRange as an AXValue, for range-taking parameterized attributes.
    public static func value(_ range: CFRange) -> AXValue? {
        var r = range
        return AXValueCreate(.cfRange, &r)
    }
}
