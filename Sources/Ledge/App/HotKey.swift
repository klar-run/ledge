import Carbon.HIToolbox

/// System-wide shortcut through Carbon's RegisterEventHotKey.
/// Unlike an NSEvent global key monitor, it needs no Accessibility permission, and it
/// consumes the key press so the frontmost app never sees it.
final class HotKey {
    private var ref: EventHotKeyRef?
    private let id: UInt32
    /// `noErr` when registered. `eventHotKeyExistsErr` means another app already holds these keys.
    let status: OSStatus

    nonisolated(unsafe) private static var handlers: [UInt32: @MainActor () -> Void] = [:]
    nonisolated(unsafe) private static var installed = false
    nonisolated(unsafe) private static var nextID: UInt32 = 1

    convenience init(_ combo: KeyCombo, action: @escaping @MainActor () -> Void) {
        self.init(keyCode: Int(combo.keyCode), modifiers: Int(combo.modifiers), action: action)
    }

    /// - Parameters:
    ///   - keyCode: a `kVK_*` constant, e.g. `kVK_Space`
    ///   - modifiers: Carbon flags, e.g. `controlKey | optionKey`
    init(keyCode: Int, modifiers: Int, action: @escaping @MainActor () -> Void) {
        HotKey.installHandlerIfNeeded()
        id = HotKey.nextID
        HotKey.nextID += 1
        HotKey.handlers[id] = action
        let hotKeyID = EventHotKeyID(signature: OSType(0x4C44_4745) /* 'LDGE' */, id: id)
        status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID,
                                     GetApplicationEventTarget(), 0, &ref)
    }

    var isRegistered: Bool { status == noErr && ref != nil }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        HotKey.handlers[id] = nil
    }

    private static func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.handlers[id]?() } }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
