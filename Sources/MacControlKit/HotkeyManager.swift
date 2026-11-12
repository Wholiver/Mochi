import Foundation
import CoreGraphics

public enum HotkeyManager {
    public static func postKey(code: CGKeyCode, flags: CGEventFlags = []) {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(10_000) // 10ms hold
        up.post(tap: .cghidEventTap)
    }

    public static func parseModifierFlags(_ modifiers: [String]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for mod in modifiers {
            switch mod.lowercased().trimmingCharacters(in: .whitespaces) {
            case "cmd", "command":
                flags.insert(.maskCommand)
            case "shift":
                flags.insert(.maskShift)
            case "ctrl", "control":
                flags.insert(.maskControl)
            case "opt", "alt", "option":
                flags.insert(.maskAlternate)
            default:
                break
            }
        }
        return flags
    }

    public static func postShortcut(_ shortcutStr: String) -> Bool {
        let parts = shortcutStr
            .split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { return false }

        var flags: CGEventFlags = []
        var targetKeyCode: CGKeyCode?

        for part in parts {
            let lower = part.lowercased()
            switch lower {
            case "cmd", "command":
                flags.insert(.maskCommand)
            case "shift":
                flags.insert(.maskShift)
            case "ctrl", "control":
                flags.insert(.maskControl)
            case "opt", "alt", "option":
                flags.insert(.maskAlternate)
            default:
                if let (code, requiresShift) = parseKeyWithShift(part) {
                    targetKeyCode = code
                    if requiresShift {
                        flags.insert(.maskShift)
                    }
                } else if let code = parseKeyCode(lower) {
                    targetKeyCode = code
                }
            }
        }

        guard let code = targetKeyCode else { return false }
        postKey(code: code, flags: flags)
        return true
    }

    /// Handles shifted symbols like !, @, #, $, %, ^, &, *, (, ), _, +, {, }, |, :, ", <, >, ?, ~
    public static func parseKeyWithShift(_ symbol: String) -> (code: CGKeyCode, requiresShift: Bool)? {
        switch symbol {
        case "!": return (0x12, true) // 1
        case "@": return (0x13, true) // 2
        case "#": return (0x14, true) // 3
        case "$": return (0x15, true) // 4
        case "%": return (0x17, true) // 5
        case "^": return (0x16, true) // 6
        case "&": return (0x1A, true) // 7
        case "*": return (0x1C, true) // 8
        case "(": return (0x19, true) // 9
        case ")": return (0x1D, true) // 0
        case "_": return (0x1B, true) // -
        case "+": return (0x18, true) // =
        case "{": return (0x21, true) // [
        case "}": return (0x1E, true) // ]
        case "|": return (0x2A, true) // \
        case ":": return (0x29, true) // ;
        case "\"": return (0x27, true) // '
        case "<": return (0x2B, true) // ,
        case ">": return (0x2F, true) // .
        case "?": return (0x2C, true) // /
        case "~": return (0x32, true) // `
        default:
            if let code = parseKeyCode(symbol.lowercased()) {
                return (code, false)
            }
            return nil
        }
    }

    public static func postText(_ text: String) {
        for char in text {
            let utf16 = Array(String(char).utf16)
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else {
                continue
            }
            down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            down.post(tap: .cghidEventTap)
            usleep(2_000) // 2ms between characters
            up.post(tap: .cghidEventTap)
        }
    }

    public static func parseKeyCode(_ name: String) -> CGKeyCode? {
        switch name.lowercased() {
        case "return", "enter": return 0x24
        case "tab": return 0x30
        case "space": return 0x31
        case "backspace", "delete", "del": return 0x33
        case "forwarddelete": return 0x75
        case "capslock": return 0x39
        case "escape", "esc": return 0x35
        case "command", "cmd": return 0x37
        case "shift": return 0x38
        case "option", "opt", "alt": return 0x3A
        case "control", "ctrl": return 0x3B
        case "left": return 0x7B
        case "right": return 0x7C
        case "down": return 0x7D
        case "up": return 0x7E
        case "pageup": return 0x74
        case "pagedown": return 0x79
        case "home": return 0x73
        case "end": return 0x77
        case "f1": return 0x7A
        case "f2": return 0x78
        case "f3": return 0x63
        case "f4": return 0x76
        case "f5": return 0x60
        case "f6": return 0x61
        case "f7": return 0x62
        case "f8": return 0x64
        case "f9": return 0x65
        case "f10": return 0x6D
        case "f11": return 0x67
        case "f12": return 0x6F

        // Letters
        case "a": return 0x00
        case "s": return 0x01
        case "d": return 0x02
        case "f": return 0x03
        case "h": return 0x04
        case "g": return 0x05
        case "z": return 0x06
        case "x": return 0x07
        case "c": return 0x08
        case "v": return 0x09
        case "b": return 0x0B
        case "q": return 0x0C
        case "w": return 0x0D
        case "e": return 0x0E
        case "r": return 0x0F
        case "y": return 0x10
        case "t": return 0x11
        case "1": return 0x12
        case "2": return 0x13
        case "3": return 0x14
        case "4": return 0x15
        case "6": return 0x16
        case "5": return 0x17
        case "=": return 0x18
        case "9": return 0x19
        case "7": return 0x1A
        case "-": return 0x1B
        case "8": return 0x1C
        case "0": return 0x1D
        case "]": return 0x1E
        case "o": return 0x1F
        case "u": return 0x20
        case "[": return 0x21
        case "i": return 0x22
        case "p": return 0x23
        case "l": return 0x25
        case "j": return 0x26
        case "'": return 0x27
        case "k": return 0x28
        case ";": return 0x29
        case "\\": return 0x2A
        case ",": return 0x2B
        case "/": return 0x2C
        case "n": return 0x2D
        case "m": return 0x2E
        case ".": return 0x2F
        case "`": return 0x32
        default: return nil
        }
    }
}
