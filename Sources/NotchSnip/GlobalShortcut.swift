import Carbon.HIToolbox

/// Shortcuts that work from any app. Carbon is old, but it's the only built-in way to get them
/// without asking for permission to watch the keyboard.
@MainActor
enum GlobalShortcut: UInt32, CaseIterable {
    case clipboard = 1, captureScreen, captureArea, captureWindow, draw

    private static var actions: [UInt32: () -> Void] = [:]
    private static var isListening = false

    private var key: (code: Int, name: String) {
        switch self {
        case .clipboard: (kVK_ANSI_V, "V")
        case .captureScreen: (kVK_ANSI_3, "3")
        case .captureArea: (kVK_ANSI_4, "4")
        case .captureWindow: (kVK_ANSI_5, "5")
        case .draw: (kVK_ANSI_P, "P")
        }
    }

    var label: String { "⌃⌥\(key.name)" }

    func register(_ action: @escaping () -> Void) {
        Self.listen()
        Self.actions[rawValue] = action
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4E42_5244), id: rawValue)  // "NBRD"
        let status = RegisterEventHotKey(
            UInt32(key.code), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &reference)
        if status != noErr { NSLog("NotchSnip couldn't register \(label): \(status)") }
    }

    static func perform(_ id: UInt32) { actions[id]?() }

    /// One listener serves every shortcut, and the event says which one was pressed.
    private static func listen() {
        guard !isListening else { return }
        isListening = true
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr else { return status }
            let number = id.id
            MainActor.assumeIsolated { GlobalShortcut.perform(number) }
            return noErr
        }, 1, &pressed, nil, nil)
    }
}
