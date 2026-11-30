import SwiftUI

/// Everything that can live in the panel. Order in `AppSettings.enabledModules` = order on screen.
enum ModuleKind: String, CaseIterable, Codable, Identifiable {
    case ai, devTools, nowPlaying, timer, calendar, clipboard, shelf, notes, system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ai: "Ask AI"
        case .devTools: "Dev Tools"
        case .nowPlaying: "Now Playing"
        case .timer: "Focus Timer"
        case .calendar: "Up Next"
        case .clipboard: "Clipboard"
        case .shelf: "File Shelf"
        case .notes: "Quick Note"
        case .system: "System"
        }
    }

    var blurb: String {
        switch self {
        case .ai: "Claude or on-device AI, with one-tap clipboard actions"
        case .devTools: "JSON, Base64, JWT, timestamps, UUIDs: one tap on the clipboard"
        case .nowPlaying: "Music and Spotify, with a waveform beside the camera"
        case .timer: "Pomodoro countdown that lives in the notch"
        case .calendar: "Today's next events, with a heads-up 5 minutes before"
        case .clipboard: "Recent text you copied, one click to copy again"
        case .shelf: "Drag files onto the notch, keep them, AirDrop them"
        case .notes: "A scratchpad that is always one shortcut away"
        case .system: "Battery, keep-awake, and a color picker"
        }
    }

    var symbol: String {
        switch self {
        case .ai: "sparkles"
        case .devTools: "hammer.fill"
        case .nowPlaying: "music.note"
        case .timer: "timer"
        case .calendar: "calendar"
        case .clipboard: "doc.on.clipboard.fill"
        case .shelf: "tray.full.fill"
        case .notes: "note.text"
        case .system: "cpu.fill"
        }
    }

    var tint: Color {
        switch self {
        case .ai: .purple
        case .devTools: .teal
        case .nowPlaying: .pink
        case .timer: .orange
        case .calendar: .red
        case .clipboard: .blue
        case .shelf: .cyan
        case .notes: .yellow
        case .system: .green
        }
    }

    /// Columns in the 2-column home grid.
    var span: Int { self == .ai || self == .devTools ? 2 : 1 }
    /// Card height on the home grid.
    var height: CGFloat {
        switch self {
        case .ai: 44
        case .devTools: 126
        default: 132
        }
    }
}

/// One-tap presets ("Sets") in Settings.
struct ModuleSet: Identifiable {
    let id: String
    let symbol: String
    let modules: [ModuleKind]

    static let all: [ModuleSet] = [
        ModuleSet(id: "Essentials", symbol: "star.fill", modules: [.nowPlaying, .calendar, .timer, .system]),
        ModuleSet(id: "Developer", symbol: "chevron.left.forwardslash.chevron.right", modules: [.ai, .devTools, .clipboard, .notes, .timer, .system]),
        ModuleSet(id: "Creator", symbol: "paintpalette.fill", modules: [.ai, .shelf, .nowPlaying, .clipboard, .system]),
        ModuleSet(id: "Focus", symbol: "moon.fill", modules: [.timer, .notes, .calendar]),
        ModuleSet(id: "Everything", symbol: "square.grid.3x3.fill", modules: ModuleKind.allCases),
    ]
}

enum PanelTab: Int, CaseIterable {
    case home, ai, settings

    var symbol: String {
        switch self {
        case .home: "square.grid.2x2.fill"
        case .ai: "sparkles"
        case .settings: "gearshape.fill"
        }
    }
}

/// What the island shows beside the camera while closed (iPhone "compact" Live Activity).
enum LiveActivity: Equatable {
    case charging, ai, timer, music
}
