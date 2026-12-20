// Overpin's two global shortcuts through Carbon's RegisterEventHotKey, which needs no permission:
// ⌃⌥P pins the front window, ⌃⌥⇧P turns click-through off on every pin. Each can be switched off in Settings.

import Carbon.HIToolbox
import Foundation

struct Shortcut: Sendable {
    let id: UInt32
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String
}

enum Shortcuts {
    static let pinFront = Shortcut(id: 1, keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥P")
    static let clickThroughOff = Shortcut(id: 2, keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey | shiftKey), label: "⌃⌥⇧P")
}

@MainActor
final class Hotkeys {
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private let action: @MainActor (UInt32) -> Void

    nonisolated(unsafe) private static var current: Hotkeys?

    init(action: @escaping @MainActor (UInt32) -> Void) {
        self.action = action
        Hotkeys.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard status == noErr, hk.signature == Hotkeys.signature else { return OSStatus(eventNotHandledErr) }
            let id = hk.id
            DispatchQueue.main.async { MainActor.assumeIsolated { Hotkeys.current?.action(id) } }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    nonisolated static let signature = OSType(0x4F56_5052) // 'OVPR'

    /// Turns a shortcut on or off. Returns false if another app already owns it.
    @discardableResult
    func set(_ shortcut: Shortcut, enabled: Bool) -> Bool {
        if let ref = refs[shortcut.id] { UnregisterEventHotKey(ref); refs[shortcut.id] = nil }
        guard enabled else { return true }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Hotkeys.signature, id: shortcut.id)
        guard RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return false }
        refs[shortcut.id] = ref
        return true
    }
}
