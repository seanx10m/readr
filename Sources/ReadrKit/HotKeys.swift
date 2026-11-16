import Carbon

/// A registered global hotkey. Pass it back to `HotKeyCenter.unregister` to release it.
public struct HotKeyToken: Hashable, Sendable {
    fileprivate let id: UInt32
}

/// Global hotkeys via Carbon `RegisterEventHotKey`: no Accessibility permission needed,
/// and the keystroke is swallowed so the frontmost app never sees it.
///
/// Key codes are virtual key codes (`kVK_ANSI_6`); modifiers are Carbon masks
/// (`cmdKey | shiftKey`).
@MainActor
public final class HotKeyCenter {
    public static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var handlerInstalled = false

    private init() {}

    /// Registers `keyCode` + `modifiers`. Returns nil when another app already owns the combination.
    @discardableResult
    public func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> HotKeyToken? {
        installHandler()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x5244_5221), id: id) // 'RDR!'
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return nil }
        refs[id] = ref
        actions[id] = action
        return HotKeyToken(id: id)
    }

    public func unregister(_ token: HotKeyToken) {
        if let ref = refs[token.id] { UnregisterEventHotKey(ref) }
        refs[token.id] = nil
        actions[token.id] = nil
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return noErr }
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            let id = hkID.id
            // Carbon delivers application-target events on the main thread.
            MainActor.assumeIsolated { HotKeyCenter.shared.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
