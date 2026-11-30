import AppKit
import SwiftUI

enum IslandMaterial: String, CaseIterable, Codable, Identifiable {
    case glass, midnight
    var id: String { rawValue }
    var label: String { self == .glass ? "Liquid Glass" : "Midnight" }
}

enum AccentMode: String, CaseIterable, Codable, Identifiable {
    case vivid, system
    var id: String { rawValue }
    var label: String { self == .vivid ? "Vivid" : "System accent" }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// All color decisions in one place. Views read it from the environment, so switching
/// Vivid ↔ System accent (or changing the macOS accent color) repaints everything at once.
struct Palette {
    var mode: AccentMode

    /// The "Apple Intelligence" style spectrum used for AI and the thinking glow.
    static let intelligence: [Color] = [
        Color(hex: 0xB36BFF), Color(hex: 0xFF5FB0), Color(hex: 0xFF9A4D), Color(hex: 0x4DC9FF),
    ]

    private static let vivid: [ModuleKind: [Color]] = [
        .ai: [Color(hex: 0xB36BFF), Color(hex: 0xFF5FB0)],
        .devTools: [Color(hex: 0x34E3C4), Color(hex: 0x4C8DFF)],
        .nowPlaying: [Color(hex: 0xFF4F8B), Color(hex: 0xFF8F5A)],
        .timer: [Color(hex: 0xFF9500), Color(hex: 0xFFC94D)],
        .calendar: [Color(hex: 0xFF5A5F), Color(hex: 0xFF8FB8)],
        .clipboard: [Color(hex: 0x4C8DFF), Color(hex: 0x8A6BFF)],
        .shelf: [Color(hex: 0x2ED3FF), Color(hex: 0x2FE6C0)],
        .notes: [Color(hex: 0xFFD84A), Color(hex: 0xFFAA33)],
        .system: [Color(hex: 0x3DE08F), Color(hex: 0x2EC8FF)],
    ]

    func colors(_ k: ModuleKind) -> [Color] {
        mode == .system ? [.accentColor, .accentColor.opacity(0.7)] : (Self.vivid[k] ?? [.white, .gray])
    }

    func tint(_ k: ModuleKind) -> Color { colors(k)[0] }

    func gradient(_ k: ModuleKind) -> LinearGradient {
        LinearGradient(colors: colors(k), startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Primary actions: send button, focus ring, active state.
    var accent: Color { mode == .system ? .accentColor : Self.intelligence[0] }

    var accentGradient: LinearGradient {
        mode == .system
            ? LinearGradient(colors: [.accentColor, .accentColor.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(colors: Array(Self.intelligence.prefix(3)), startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette(mode: .vivid)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// Behind-window blur for macOS 14/15, where SwiftUI's Liquid Glass isn't available.
struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active          // stay vivid even though the panel never activates the app
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
