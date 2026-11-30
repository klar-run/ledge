import Foundation
import ServiceManagement

enum AIBackendKind: String, CaseIterable, Codable, Identifiable {
    case claudeCode, claudeAPI, onDevice
    var id: String { rawValue }
    var label: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeAPI: "Claude API"
        case .onDevice: "On-device"
        }
    }
}

/// How the island behaves on screens without a camera notch (M1 MacBook Air/Pro 13", external displays).
enum NotchlessStyle: String, CaseIterable, Codable, Identifiable {
    case tab, hidden
    var id: String { rawValue }
    var label: String { self == .tab ? "Always show" : "Hide until hover" }
}

enum DisplayChoice: String, CaseIterable, Codable, Identifiable {
    case automatic, builtIn, main
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: "Auto"
        case .builtIn: "Built-in"
        case .main: "Main"
        }
    }
}

/// Persistent preferences (UserDefaults). Every change is saved immediately.
@MainActor
final class AppSettings: ObservableObject {
    private let d: UserDefaults

    @Published var enabledModules: [ModuleKind] { didSet { save(enabledModules.map(\.rawValue), "modules") } }
    @Published var aiBackend: AIBackendKind { didSet { save(aiBackend.rawValue, "aiBackend") } }
    @Published var openOnHover: Bool { didSet { save(openOnHover, "openOnHover") } }
    @Published var haptics: Bool { didSet { save(haptics, "haptics") } }
    @Published var notchlessStyle: NotchlessStyle { didSet { save(notchlessStyle.rawValue, "notchlessStyle") } }
    @Published var display: DisplayChoice { didSet { save(display.rawValue, "display") } }
    @Published var claudePath: String { didSet { save(claudePath, "claudePath") } }
    @Published var material: IslandMaterial { didSet { save(material.rawValue, "material") } }
    /// Mirrors macOS 27's Liquid Glass slider: 0 = clear, 1 = fully tinted (smoked).
    @Published var glassTint: Double { didSet { save(glassTint, "glassTint") } }
    @Published var accentMode: AccentMode { didSet { save(accentMode.rawValue, "accentMode") } }
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginError: String?

    init(defaults: UserDefaults = .standard) {
        d = defaults
        let stored = (d.stringArray(forKey: "modules") ?? []).compactMap(ModuleKind.init(rawValue:))
        enabledModules = d.object(forKey: "modules") == nil
            ? [.ai, .devTools, .clipboard, .timer, .nowPlaying, .system]
            : stored
        aiBackend = AIBackendKind(rawValue: d.string(forKey: "aiBackend") ?? "") ?? .claudeCode
        openOnHover = d.object(forKey: "openOnHover") as? Bool ?? false
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        notchlessStyle = NotchlessStyle(rawValue: d.string(forKey: "notchlessStyle") ?? "") ?? .tab
        display = DisplayChoice(rawValue: d.string(forKey: "display") ?? "") ?? .automatic
        claudePath = d.string(forKey: "claudePath") ?? ""
        material = IslandMaterial(rawValue: d.string(forKey: "material") ?? "") ?? .glass
        glassTint = d.object(forKey: "glassTint") as? Double ?? 0.5
        accentMode = AccentMode(rawValue: d.string(forKey: "accentMode") ?? "") ?? .vivid
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func isEnabled(_ m: ModuleKind) -> Bool { enabledModules.contains(m) }

    func toggle(_ m: ModuleKind) {
        if let i = enabledModules.firstIndex(of: m) { enabledModules.remove(at: i) } else { enabledModules.append(m) }
    }

    func move(_ m: ModuleKind, by offset: Int) {
        guard let i = enabledModules.firstIndex(of: m) else { return }
        let j = i + offset
        guard enabledModules.indices.contains(j) else { return }
        enabledModules.swapAt(i, j)
    }

    func apply(_ set: ModuleSet) { enabledModules = set.modules }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "Move Ledge.app to /Applications first"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func save(_ value: Any, _ key: String) { d.set(value, forKey: key) }
}
