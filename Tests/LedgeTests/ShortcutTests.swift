import AppKit
import Carbon.HIToolbox
import Testing
@testable import Ledge

@MainActor
@Suite struct ShortcutTests {
    private func freshDefaults() -> UserDefaults {
        let name = "ledge-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func displaysModifiersInAppleOrder() {
        let c = KeyCombo(keyCode: kVK_ANSI_K, modifiers: cmdKey | shiftKey | optionKey | controlKey, key: "K")
        #expect(c.display == "⌃⌥⇧⌘K")
        #expect(c.cocoaFlags == [.control, .option, .shift, .command])
    }

    @Test func recordingNeedsAModifier() {
        #expect(KeyCombo(keyCode: UInt16(kVK_ANSI_L), flags: [], characters: "l") == nil)
        #expect(KeyCombo(keyCode: UInt16(kVK_ANSI_L), flags: [.shift], characters: "L") == nil)
        #expect(KeyCombo(keyCode: UInt16(kVK_Option), flags: [.option], characters: "") == nil)  // a bare modifier
        let c = KeyCombo(keyCode: UInt16(kVK_Space), flags: [.control, .option], characters: " ")
        #expect(c?.display == "⌃⌥Space")
        #expect(KeyCombo(keyCode: UInt16(kVK_ANSI_J), flags: [.command, .option], characters: "j")?.display == "⌥⌘J")
    }

    /// Regression: the panel's toggle used to be ⌃⌥Space, which macOS reserves for
    /// "Select next input source", so on Macs with more than one keyboard layout it never fired.
    @Test func defaultsAvoidKnownConflicts() {
        let combos = ShortcutAction.allCases.map(\.defaultCombo)
        #expect(Set(combos).count == combos.count, "two actions share a default")
        let ctrlOpt = UInt32(controlKey | optionKey)
        // macOS input sources, plus what Rectangle (a common developer window manager) ships with.
        let reserved: Set<Int> = [kVK_Space, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Return,
                                  kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_T,
                                  kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_Equal, kVK_ANSI_Minus, kVK_Delete]
        for c in combos where c.modifiers == ctrlOpt {
            #expect(!reserved.contains(Int(c.keyCode)), "\(c.display) clashes with a common shortcut")
        }
        // The real system table on a stock Mac: ⌃Space and ⌃⌥Space switch input sources.
        let table: [String: Any] = [
            "60": ["enabled": true, "value": ["parameters": [32, 49, 262144], "type": "standard"]],
            "61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]],
        ]
        for c in combos { #expect(Shortcuts.systemConflict(c, table: table) == nil) }
    }

    @Test func detectsSystemConflicts() {
        let table: [String: Any] = [
            "61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]],
            "64": ["enabled": false, "value": ["parameters": [32, 49, 1048576], "type": "standard"]],
        ]
        let ctrlOptSpace = KeyCombo(keyCode: kVK_Space, modifiers: controlKey | optionKey, key: "Space")
        #expect(Shortcuts.systemConflict(ctrlOptSpace, table: table) == "Select next input source")
        let cmdSpace = KeyCombo(keyCode: kVK_Space, modifiers: cmdKey, key: "Space")
        #expect(Shortcuts.systemConflict(cmdSpace, table: table) == nil)              // disabled in the table
        #expect(Shortcuts.systemConflict(ctrlOptSpace, table: nil) == nil)
    }

    @Test func savesAndRestoresBindings() {
        let d = freshDefaults()
        let s = Shortcuts(defaults: d)
        let combo = KeyCombo(keyCode: kVK_ANSI_M, modifiers: cmdKey | optionKey, key: "M")
        s.set(.toggle, combo)
        #expect(Shortcuts(defaults: d).combo(.toggle) == combo)
        s.resetAll()
        #expect(Shortcuts(defaults: d).combo(.toggle) == ShortcutAction.toggle.defaultCombo)
    }

    @Test func takingAnotherActionsKeysGivesItsDefaultBack() {
        let s = Shortcuts(defaults: freshDefaults())
        let custom = KeyCombo(keyCode: kVK_ANSI_M, modifiers: cmdKey | optionKey, key: "M")
        s.set(.timer, custom)
        s.set(.askAI, custom)                       // steal the timer's keys
        #expect(s.combo(.askAI) == custom)
        #expect(s.combo(.timer) == ShortcutAction.timer.defaultCombo)
        let all = ShortcutAction.allCases.map(s.combo)
        #expect(Set(all).count == all.count)
    }

    /// Registers each default for real with the system (then releases it), so a typo in a key code
    /// or a combo another process already owns shows up here instead of as a dead shortcut.
    @Test func defaultsRegisterWithTheSystem() {
        for action in ShortcutAction.allCases {
            let hk = HotKey(action.defaultCombo) {}
            #expect(hk.status == noErr || hk.status == OSStatus(eventHotKeyExistsErr),
                    "\(action.defaultCombo.display): \(hk.status)")
        }
    }
}
