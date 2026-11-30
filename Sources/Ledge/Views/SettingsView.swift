import SwiftUI

/// Settings tab: one-tap module Sets, add/remove/reorder modules, AI backend, display and behavior.
struct SettingsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var ai: AIService
    @ObservedObject var shortcuts: Shortcuts
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                setsSection
                shortcutsSection
                appearanceSection
                modulesSection
                aiSection
                displaySection
                behaviorSection
            }
            .padding(.horizontal, model.contentInset)
            .padding(.top, 10)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.never)
    }

    // MARK: Sets

    private var setsSection: some View {
        section("Sets", detail: "One tap swaps the whole layout") {
            HStack(spacing: 6) {
                ForEach(ModuleSet.all) { set in
                    Chip(label: set.id, symbol: set.symbol, active: settings.enabledModules == set.modules, tint: .white) {
                        withAnimation(.islandMorph) { settings.apply(set) }
                    }
                }
            }
        }
    }

    // MARK: Appearance

    private var appearanceSection: some View {
        section("Appearance", detail: settings.material == .glass ? "Glass is smoked over the camera so it still blends with the notch" : "Pure black, like the iPhone") {
            VStack(alignment: .leading, spacing: 10) {
                labeled("Material") {
                    Picker("", selection: $settings.material) {
                        ForEach(IslandMaterial.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 230)
                }
                if settings.material == .glass {
                    labeled("Glass") {
                        HStack(spacing: 8) {
                            Text("Clear").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                            Slider(value: $settings.glassTint, in: 0...1).controlSize(.mini).frame(width: 150).tint(palette.accent)
                            Text("Tinted").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
                labeled("Colors") {
                    HStack(spacing: 6) {
                        ForEach(AccentMode.allCases) { mode in
                            Chip(label: mode.label, symbol: mode == .vivid ? "paintpalette.fill" : "circle.lefthalf.filled",
                                 active: settings.accentMode == mode, tint: .white,
                                 fill: mode == .vivid ? LinearGradient(colors: Palette.intelligence, startPoint: .leading, endPoint: .trailing)
                                                      : LinearGradient(colors: [.accentColor, .accentColor.opacity(0.7)], startPoint: .leading, endPoint: .trailing)) {
                                withAnimation(.easeInOut(duration: 0.3)) { settings.accentMode = mode }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Modules

    private var modulesSection: some View {
        let ordered = settings.enabledModules + ModuleKind.allCases.filter { !settings.isEnabled($0) }
        return section("Modules", detail: "\(settings.enabledModules.count) on · the Home panel grows to fit") {
            VStack(spacing: 2) {
                ForEach(ordered) { kind in
                    ModuleRow(kind: kind, settings: settings)
                }
            }
            .animation(.islandMorph, value: settings.enabledModules)
        }
    }

    // MARK: AI

    private var aiSection: some View {
        section("AI", detail: ai.backendProblem ?? "Ready") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $settings.aiBackend) {
                    ForEach(AIBackendKind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch settings.aiBackend {
                case .claudeCode:
                    field("Path to claude", text: $settings.claudePath, placeholder: "Auto-detect (~/.local/bin/claude)")
                    note("Uses your Claude Code login, so no API key is needed.")
                case .claudeAPI:
                    HStack {
                        Text("API key").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).frame(width: 90, alignment: .leading)
                        SecureField("sk-ant-…", text: $ai.apiKey)
                            .textFieldStyle(.plain).font(.system(size: 12))
                            .padding(.horizontal, 8).frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.08)))
                    }
                    note("Stored in your Keychain. Model: \(ClaudeAPIBackend.model).")
                case .onDevice:
                    note("Apple's on-device model: private, free, works offline. Needs macOS 26 and Apple Intelligence.")
                }
            }
        }
    }

    // MARK: Display (notch / notchless / external)

    private var displaySection: some View {
        let c = model.cutout
        let detected = c.hasHardwareNotch
            ? "Camera notch \(Int(c.size.width))×\(Int(c.size.height)) pt on \(c.screenName)"
            : "No notch on \(c.screenName): using a virtual island"
        return section("Display", detail: detected) {
            VStack(alignment: .leading, spacing: 8) {
                labeled("Show on") {
                    Picker("", selection: $settings.display) {
                        ForEach(DisplayChoice.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
                }
                labeled("No-notch screens") {
                    Picker("", selection: $settings.notchlessStyle) {
                        ForEach(NotchlessStyle.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 230)
                }
            }
        }
    }

    // MARK: Behavior

    private var behaviorSection: some View {
        section("Behavior") {
            VStack(spacing: 6) {
                toggle("Open the panel on hover", isOn: $settings.openOnHover)
                toggle("Trackpad haptics", isOn: $settings.haptics)
                toggle("Launch at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }))
                if let err = settings.launchAtLoginError { note(err) }
            }
        }
    }

    private var shortcutsSection: some View {
        let issues = shortcuts.problems.count
        return section("Shortcuts", detail: issues == 0 ? "Click one to change it" : "\(issues) can't fire: click to pick other keys") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(ShortcutAction.allCases) { action in
                    ShortcutRow(action: action, shortcuts: shortcuts)
                }
                HStack {
                    shortcut("⌘1 ⌘2 ⌘3", "Switch tabs · Esc closes")
                    Spacer()
                    Button("Reset to defaults") { shortcuts.resetAll() }
                        .buttonStyle(.plain).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
                shortcut("Pull ↓ / swipe ↑", "Open / close by dragging (trackpad or touch screen)")
            }
        }
    }

    // MARK: Building blocks

    private func section<Content: View>(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.6).foregroundStyle(.white.opacity(0.45))
                if let detail {
                    Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.35)).lineLimit(1)
                }
            }
            content()
        }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45)).fixedSize(horizontal: false, vertical: true)
    }

    private func labeled<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
            Spacer()
            c()
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).frame(width: 90, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain).font(.system(size: 12))
                .padding(.horizontal, 8).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.08)))
        }
    }

    private func toggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)) }
            .toggleStyle(.switch).controlSize(.mini).tint(palette.accent)
    }

    private func shortcut(_ keys: String, _ what: String) -> some View {
        HStack {
            Text(keys).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.8)).frame(width: 90, alignment: .leading)
            Text(what).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
        }
    }
}

private struct ModuleRow: View {
    let kind: ModuleKind
    @ObservedObject var settings: AppSettings
    @State private var hovering = false
    @Environment(\.palette) private var palette


    var body: some View {
        let on = settings.isEnabled(kind)
        HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? AnyShapeStyle(palette.gradient(kind)) : AnyShapeStyle(.white.opacity(0.1))))
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(on ? 1 : 0.6))
                Text(kind.blurb).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            }
            Spacer(minLength: 6)
            if on && hovering {
                HStack(spacing: 2) {
                    Button { settings.move(kind, by: -1) } label: { Image(systemName: "chevron.up") }
                    Button { settings.move(kind, by: 1) } label: { Image(systemName: "chevron.down") }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.6))
                .transition(.opacity)
            }
            Toggle("", isOn: Binding(get: { on }, set: { _ in settings.toggle(kind) }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(palette.tint(kind))
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(hovering ? 0.06 : 0)))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

/// One global shortcut: what it does, its keys (click to record new ones), and why it can't fire, if so.
private struct ShortcutRow: View {
    let action: ShortcutAction
    @ObservedObject var shortcuts: Shortcuts
    @Environment(\.palette) private var palette

    var body: some View {
        let recording = shortcuts.recording == action
        let problem = shortcuts.problems[action]
        HStack(spacing: 8) {
            Button {
                shortcuts.recording = recording ? nil : action
            } label: {
                Text(recording ? "Press keys…" : shortcuts.combo(action).display)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(recording ? .black : .white.opacity(0.9))
                    .frame(minWidth: 78)
                    .frame(height: 22)
                    .background(Capsule().fill(recording ? AnyShapeStyle(palette.accentGradient) : AnyShapeStyle(.white.opacity(0.1))))
                    .overlay(Capsule().strokeBorder(problem != nil ? .orange : .white.opacity(0.1), lineWidth: 1))
            }
            .buttonStyle(PressStyle())
            .help(recording ? "Press ⌃, ⌥ or ⌘ with a key. Esc cancels." : "Click, then press new keys")
            Text(action.title).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 4)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
            }
        }
        .animation(.snappy, value: recording)
    }
}
