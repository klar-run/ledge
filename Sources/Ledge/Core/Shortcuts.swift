import AppKit
import Carbon.HIToolbox

/// A key plus Carbon modifier flags, as `RegisterEventHotKey` takes them.
struct KeyCombo: Codable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt32          // cmdKey | shiftKey | optionKey | controlKey
    var key: String                // what's printed on the key: "L", "Space", "↩"

    var display: String {
        (modifiers & UInt32(controlKey) != 0 ? "⌃" : "")
            + (modifiers & UInt32(optionKey) != 0 ? "⌥" : "")
            + (modifiers & UInt32(shiftKey) != 0 ? "⇧" : "")
            + (modifiers & UInt32(cmdKey) != 0 ? "⌘" : "")
            + key
    }

    /// The same modifiers as AppKit flags (what the system shortcut table stores).
    var cocoaFlags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        return f
    }

    static func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    /// A global shortcut needs ⌃, ⌥ or ⌘. Shift alone would swallow normal typing.
    init?(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) {
        let mods = Self.carbon(flags.intersection(.deviceIndependentFlagsMask))
        guard mods & UInt32(controlKey | optionKey | cmdKey) != 0,
              !Self.modifierKeyCodes.contains(Int(keyCode)) else { return nil }
        self.keyCode = UInt32(keyCode)
        self.modifiers = mods
        self.key = Self.name(for: Int(keyCode)) ?? (characters ?? "?").uppercased()
    }

    init(keyCode: Int, modifiers: Int, key: String) {
        self.keyCode = UInt32(keyCode)
        self.modifiers = UInt32(modifiers)
        self.key = key
    }

    private static let modifierKeyCodes: Set<Int> = [
        kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption,
        kVK_Control, kVK_RightControl, kVK_CapsLock, kVK_Function,
    ]

    static func name(for keyCode: Int) -> String? {
        switch keyCode {
        case kVK_Space: "Space"
        case kVK_Return: "↩"
        case kVK_Tab: "⇥"
        case kVK_Delete: "⌫"
        case kVK_ForwardDelete: "⌦"
        case kVK_Escape: "⎋"
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_UpArrow: "↑"
        case kVK_DownArrow: "↓"
        case kVK_ANSI_Grave: "`"
        case kVK_F1: "F1"
        case kVK_F2: "F2"
        case kVK_F3: "F3"
        case kVK_F4: "F4"
        case kVK_F5: "F5"
        case kVK_F6: "F6"
        case kVK_F7: "F7"
        case kVK_F8: "F8"
        case kVK_F9: "F9"
        case kVK_F10: "F10"
        case kVK_F11: "F11"
        case kVK_F12: "F12"
        default: nil
        }
    }
}

/// Everything you can bind to a global shortcut.
enum ShortcutAction: String, CaseIterable, Codable, Identifiable {
    case toggle, askAI, formatJSON, timer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggle: "Open or close the panel"
        case .askAI: "Ask AI"
        case .formatJSON: "Format JSON on the clipboard"
        case .timer: "Start or pause the focus timer"
        }
    }

    /// Defaults avoid macOS's own shortcuts (⌃⌥Space switches input source) and the ones
    /// developers' window managers ship with (Rectangle uses ⌃⌥ + arrows, ↩, C, D–G, E, I–K, T, U, =, -).
    var defaultCombo: KeyCombo {
        let mods = controlKey | optionKey
        switch self {
        case .toggle: return KeyCombo(keyCode: kVK_ANSI_L, modifiers: mods, key: "L")
        case .askAI: return KeyCombo(keyCode: kVK_ANSI_A, modifiers: mods, key: "A")
        case .formatJSON: return KeyCombo(keyCode: kVK_ANSI_B, modifiers: mods, key: "B")
        case .timer: return KeyCombo(keyCode: kVK_ANSI_P, modifiers: mods, key: "P")
        }
    }
}

/// User-chosen global shortcuts, saved in UserDefaults. The controller registers them and
/// reports back any that can't work (taken by macOS or by another app).
@MainActor
final class Shortcuts: ObservableObject {
    @Published private(set) var combos: [ShortcutAction: KeyCombo]
    /// The action whose new keys are being recorded in Settings. Hotkeys are paused meanwhile.
    @Published var recording: ShortcutAction?
    @Published var problems: [ShortcutAction: String] = [:]

    private let defaults: UserDefaults
    private let key = "shortcuts"
    /// The app's instance, so small hints in views can show the current keys.
    static weak var current: Shortcuts?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var combos = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map { ($0, $0.defaultCombo) })
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: KeyCombo].self, from: data) {
            for (k, v) in saved { if let a = ShortcutAction(rawValue: k) { combos[a] = v } }
        }
        self.combos = combos
    }

    func combo(_ a: ShortcutAction) -> KeyCombo { combos[a] ?? a.defaultCombo }

    /// Binds `combo` to `action`. Another action that had the same keys gets its default back
    /// (or nothing, if that default is the same combo too).
    func set(_ action: ShortcutAction, _ combo: KeyCombo) {
        for (other, c) in combos where other != action && c == combo {
            combos[other] = other.defaultCombo == combo ? nil : other.defaultCombo
        }
        combos[action] = combo
        save()
    }

    func resetAll() {
        combos = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map { ($0, $0.defaultCombo) })
        save()
    }

    private func save() {
        let dict = Dictionary(uniqueKeysWithValues: combos.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(dict) { defaults.set(data, forKey: key) }
    }

    // MARK: System shortcut conflicts

    private static let systemNames: [Int: String] = [
        60: "Select previous input source", 61: "Select next input source",
        64: "Spotlight", 65: "Finder search window",
        32: "Mission Control", 33: "Application windows", 36: "Show Desktop",
        79: "Move left a space", 81: "Move right a space",
        28: "Screenshot", 29: "Screenshot to clipboard", 30: "Screenshot of area", 31: "Area to clipboard",
        184: "Screenshot options",
    ]

    /// Name of an enabled macOS shortcut that uses the same keys, if any.
    /// Reads the same table System Settings › Keyboard Shortcuts edits.
    static func systemConflict(_ combo: KeyCombo,
                               table: [String: Any]? = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
                                   .dictionary(forKey: "AppleSymbolicHotKeys")) -> String? {
        guard let table else { return nil }
        let wanted = combo.cocoaFlags.rawValue
        for (id, entry) in table {
            guard let e = entry as? [String: Any],
                  (e["enabled"] as? Bool ?? (e["enabled"] as? Int == 1)),
                  let value = e["value"] as? [String: Any],
                  let params = value["parameters"] as? [Int], params.count >= 3 else { continue }
            let flags = UInt(params[2]) & NSEvent.ModifierFlags.deviceIndependentFlagsMask.rawValue
            if params[1] == Int(combo.keyCode), flags == wanted {
                return systemNames[Int(id) ?? -1] ?? "a macOS keyboard shortcut"
            }
        }
        return nil
    }
}
