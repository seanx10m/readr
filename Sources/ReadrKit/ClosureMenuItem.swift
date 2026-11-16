import AppKit

/// An NSMenuItem that runs a closure, so non-NSObject features can build menus.
/// The item is its own target, and the menu retains the item, so nothing dangles.
/// Menus holding these should set `autoenablesItems = false` so `enabled` is honored.
public final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    public init(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = [.command],
                state: NSControl.StateValue = .off, enabled: Bool = true, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        keyEquivalentModifierMask = modifiers
        self.state = state
        isEnabled = enabled
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}
