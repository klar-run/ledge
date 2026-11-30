import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// The AppKit side: picks the screen, places the window, decides when clicks pass through,
/// and turns mouse, keyboard, hotkeys and service events into state changes on the model.
@MainActor
final class IslandController {
    let settings = AppSettings()
    let services: Services
    let model: IslandModel
    private let panel: IslandPanel
    private var screenFrame: NSRect = .zero
    private var canvas = CGSize(width: 900, height: 760)
    private var mouseInside = false
    private var monitors: [Any] = []
    private var hotKeys: [HotKey] = []
    private var bag: Set<AnyCancellable> = []
    private var dismissTask: Task<Void, Never>?
    private var hoverOpenTask: Task<Void, Never>?
    private var chargingUntil: Date?
    private var demoIndex = 0

    // Drag-and-drop detection
    private var dragPoll: Timer?
    private var dragChangeCount = 0

    init() {
        services = Services(settings: settings)
        model = IslandModel(settings: settings)
        panel = IslandPanel(contentRect: NSRect(origin: .zero, size: canvas))
        let host = IslandHostingView(rootView: IslandView(model: model, services: services))
        host.sizingOptions = []          // don't let SwiftUI resize the window
        panel.contentView = host

        model.onTap = { [weak self] in self?.tapped() }
        model.onQuit = { NSApp.terminate(nil) }
        model.onStateChange = { [weak self] _ in self?.updateMousePassThrough() }
        model.onDropFinished = { [weak self] zone, count in self?.dropFinished(zone, count) }
        model.onPullOpen = { [weak self] in
            guard let self else { return }
            self.model.state == .notification ? self.open(tab: self.model.notice?.opens) : self.open()
        }
        model.onSwipeClose = { [weak self] in self?.close() }

        wireServices()
        layout()
        panel.orderFrontRegardless()

        installMouseMonitors()
        installKeyMonitor()
        installHotKeys()
        installExternalTriggers()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.layout() } }

        // Repaint when the user changes the macOS accent color.
        NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.model.objectWillChange.send() } }

        // Re-place the island when the display preferences change.
        settings.$display.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.layout() } }.store(in: &bag)
        // Re-register global shortcuts when they change, and pause them while one is being recorded.
        services.shortcuts.$combos.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.installHotKeys() } }.store(in: &bag)
        services.shortcuts.$recording.dropFirst().removeDuplicates().sink { [weak self] _ in DispatchQueue.main.async { self?.installHotKeys() } }.store(in: &bag)
        settings.$notchlessStyle.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.layout() } }.store(in: &bag)
    }

    // MARK: - Services → island

    private func wireServices() {
        let s = services
        s.clipboard.start()

        s.timer.onChange = { [weak self] in self?.refreshActivity() }
        s.timer.onFinish = { [weak self] in
            // With the panel open, the timer card says "Time's up" instead.
            self?.notify(Notice(symbol: "timer", tint: .orange, title: "Time's up", body: "Focus session complete. Take a break.", kind: .timer))
        }
        s.nowPlaying.onChange = { [weak self] in self?.refreshActivity() }
        s.system.onPluggedIn = { [weak self] in
            guard let self else { return }
            self.chargingUntil = Date().addingTimeInterval(4)
            self.refreshActivity()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4.1))
                self?.refreshActivity()
            }
        }
        s.ai.onRunningChange = { [weak self] in self?.refreshActivity() }
        s.ai.onFinish = { [weak self] answer in
            guard let self, self.model.state != .expanded, !answer.isEmpty else { return }
            let firstLine = answer.split(separator: "\n").first.map(String.init) ?? answer
            self.notify(Notice(symbol: "sparkles", tint: .purple, title: "Answer ready", body: firstLine, opens: .ai, kind: .ai), duration: 5)
        }
        s.calendar.onSoon = { [weak self] e in
            self?.notify(Notice(symbol: "calendar", tint: .red, title: e.title,
                                body: "Starts at \(e.start.formatted(date: .omitted, time: .shortened))", opens: .home, kind: .calendar), duration: 6)
        }
    }

    /// Picks what to show beside the camera while closed. Charging (briefly) > AI > timer > music.
    private func refreshActivity() {
        let s = services
        let enabled = settings.enabledModules
        let activity: LiveActivity?
        if let until = chargingUntil, until > Date() {
            activity = .charging
        } else if s.ai.isRunning {
            activity = .ai
        } else if enabled.contains(.timer), s.timer.isRunning {
            activity = .timer
        } else if enabled.contains(.nowPlaying), s.nowPlaying.isPlaying {
            activity = .music
        } else {
            activity = nil
        }
        model.setActivity(activity)
        updateMousePassThrough()
    }

    // MARK: - Public actions

    func toggle() { model.state == .expanded ? close() : open() }

    func open(tab: PanelTab? = nil, _ why: String = #function, line: Int = #line) {
        DebugLog.write("open(tab: \(String(describing: tab))) requested by \(why):\(line) state=\(model.state)")
        dismissTask?.cancel()
        if let tab { model.select(tab) }
        model.set(.expanded)
        haptic()
        // Key window, so Esc and typing reach us. A non-activating panel keeps the other app frontmost.
        panel.makeKeyAndOrderFront(nil)
        if model.tab == .ai { model.aiFocusToken += 1 }
    }

    func close(_ why: String = #function, line: Int = #line) {
        DebugLog.write("close() requested by \(why):\(line) state=\(model.state)")
        guard model.state == .expanded else { return }
        model.set(.closed)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, self.model.state != .expanded else { return }
            if self.model.tab == .settings { self.model.select(.home) }
            // Hand keyboard focus back once the shape is tucked away.
            if self.panel.isKeyWindow {
                self.panel.orderOut(nil)
                self.panel.orderFrontRegardless()
            }
        }
    }

    func notify(_ notice: Notice, duration: TimeInterval = 3.5) {
        guard model.state != .expanded, model.state != .drop else { return }
        model.show(notice)
        scheduleDismiss(after: duration)
    }

    func notifyDemo() {
        let demos: [Notice] = [
            Notice(symbol: "checkmark.seal.fill", tint: .green, title: "Build Succeeded", body: "Ledge · 2.4s", kind: .system),
            Notice(symbol: "message.fill", tint: .blue, title: "Sara", body: "Are we still on for 3pm?", kind: .clipboard),
            Notice(symbol: "calendar", tint: .red, title: "Design review", body: "Starts in 5 minutes", opens: .home, kind: .calendar),
        ]
        notify(demos[demoIndex % demos.count])
        demoIndex += 1
    }

    // MARK: - Screen & layout

    private func targetScreen() -> NSScreen {
        let screens = NSScreen.screens
        let builtIn = screens.first { $0.isBuiltIn }
        let primary = screens.first ?? NSScreen.main!          // the one with the menu bar
        switch settings.display {
        case .automatic: return screens.first { $0.notchSize != nil } ?? primary
        case .builtIn: return builtIn ?? primary              // lid closed: fall back to primary
        case .main: return primary
        }
    }

    private func layout() {
        let screen = targetScreen()
        let simulateNoNotch = UserDefaults.standard.bool(forKey: "simulateNoNotch")
        let hardware = simulateNoNotch ? nil : screen.notchSize
        let menuBar = screen.menuBarHeight > 0 ? screen.menuBarHeight : 24
        model.cutout = CutoutInfo(
            // Never smaller than a usable minimum, whatever shape future cutouts take.
            size: hardware.map { CGSize(width: max($0.width, 120), height: max($0.height, 24)) }
                ?? CGSize(width: 200, height: min(menuBar, 32)),
            hasHardwareNotch: hardware != nil,
            screenName: screen.localizedName
        )
        screenFrame = screen.frame
        canvas = CGSize(width: max(900, model.panelWidth + 160),
                        height: min(screen.frame.height - 60, 820))
        model.maxPanelHeight = canvas.height - 40
        panel.setFrame(NSRect(x: screenFrame.midX - canvas.width / 2,
                              y: screenFrame.maxY - canvas.height,
                              width: canvas.width, height: canvas.height), display: true)
        updateMousePassThrough()
    }

    /// The island's rectangle in screen coordinates for its current state.
    private func islandRect() -> NSRect {
        var s = model.size(for: model.state)
        // A hidden virtual island (notchless screen) still listens in its slot at the top.
        if model.state == .closed { s.height = max(s.height, model.notch.height) }
        return NSRect(x: screenFrame.midX - s.width / 2, y: screenFrame.maxY - s.height,
                      width: s.width, height: s.height)
    }

    // MARK: - Mouse

    private func installMouseMonitors() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        add(NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMousePassThrough() }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
            MainActor.assumeIsolated { self?.updateMousePassThrough() }
            return event
        })
        add(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                // A tap that arrives with no hover first (touch screens, very fast clicks) lands here,
                // because the window was still letting clicks through. Treat it as a tap on the island.
                if event.type == .leftMouseDown, self.model.state != .expanded,
                   self.islandRect().insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) {
                    self.model.state == .notification ? self.open(tab: self.model.notice?.opens) : self.open()
                    return
                }
                self.close()                                    // click elsewhere closes the panel
                if event.type == .leftMouseDown { self.beginDragWatch() }
            }
        })
    }

    /// The window is big but should only catch the mouse where the island is drawn.
    private func updateMousePassThrough() {
        let inside = islandRect().insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        mouseInside = inside
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        switch model.state {
        case .closed where inside:
            model.set(.hover)
            haptic()
            scheduleHoverOpen()
        case .hover where !inside:
            hoverOpenTask?.cancel()
            model.set(.closed)
        default:
            break
        }
    }

    private func scheduleHoverOpen() {
        hoverOpenTask?.cancel()
        guard settings.openOnHover else { return }
        hoverOpenTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled, self.model.state == .hover else { return }
            self.open()
        }
    }

    private func tapped() {
        switch model.state {
        case .hover: open()
        case .notification: open(tab: model.notice?.opens)
        default: break
        }
    }

    private func scheduleDismiss(after seconds: TimeInterval) {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, self.model.state == .notification else { return }
            if self.mouseInside { self.scheduleDismiss(after: 1) } else { self.model.set(.closed) }
        }
    }

    // MARK: - Files dragged toward the notch

    /// While the mouse button is held, watch for a file drag heading to the top-center of the screen.
    /// Polling (only while pressed) is more reliable than events here: during a Finder drag, other apps
    /// don't receive regular drag events.
    private func beginDragWatch() {
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        dragPoll?.invalidate()
        let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollDrag() }
        }
        RunLoop.main.add(t, forMode: .common)
        dragPoll = t
    }

    private func pollDrag() {
        let buttonDown = NSEvent.pressedMouseButtons & 1 == 1
        if !buttonDown {
            dragPoll?.invalidate(); dragPoll = nil
            if model.state == .drop {
                // Released somewhere else: give a drop that did land a moment to be handled.
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(250))
                    if self?.model.state == .drop { self?.model.set(.closed) }
                }
            }
            return
        }
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != dragChangeCount,
              pb.types?.contains(.fileURL) == true else { return }

        let p = NSEvent.mouseLocation
        let zone = NSRect(x: screenFrame.midX - 260, y: screenFrame.maxY - model.notch.height - 140,
                          width: 520, height: model.notch.height + 140)
        let near = zone.contains(p)
        if near, model.state != .drop, model.state != .expanded {
            dismissTask?.cancel()
            model.set(.drop)
            haptic()
        } else if !near, model.state == .drop {
            model.set(.closed)
        }
        let inside = model.state == .drop && islandRect().contains(p)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
    }

    private func dropFinished(_ zone: IslandModel.DropZone, _ count: Int) {
        model.dropTarget = nil
        model.set(.closed)
        guard count > 0 else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            let files = count == 1 ? "1 file" : "\(count) files"
            self?.notify(zone == .shelf
                ? Notice(symbol: "tray.full.fill", tint: .cyan, title: "Added to Shelf", body: files, opens: .home, kind: .shelf)
                : Notice(symbol: "dot.radiowaves.left.and.right", tint: .blue, title: "AirDrop", body: "Sharing \(files)", kind: .shelf), duration: 2.5)
        }
    }

    // MARK: - Keyboard

    private func installKeyMonitor() {
        add(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handleKey(event) ?? false }
            return consumed ? nil : event
        })
    }

    /// Keys while the panel is open. Returns true when the key was used here.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard model.state == .expanded else { return false }
        if let action = services.shortcuts.recording { record(event, for: action); return true }
        if event.keyCode == UInt16(kVK_Escape) { close(); return true }
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if mods == .command, let n = Int(event.charactersIgnoringModifiers ?? ""), let tab = PanelTab(rawValue: n - 1) {
            model.select(tab); return true
        }
        return false
    }

    /// Registers the user's global shortcuts and notes any that can't fire, so Settings can say why.
    private func installHotKeys() {
        hotKeys = []                                   // unregister the old set first
        let shortcuts = services.shortcuts
        guard shortcuts.recording == nil else { shortcuts.problems = [:]; return }
        var problems: [ShortcutAction: String] = [:]
        for action in ShortcutAction.allCases {
            let combo = shortcuts.combo(action)
            let hotKey = HotKey(combo) { [weak self] in self?.perform(action) }
            if !hotKey.isRegistered {
                problems[action] = "Taken by another app"
            } else if let system = Shortcuts.systemConflict(combo) {
                problems[action] = "macOS uses it for \(system)"
            }
            hotKeys.append(hotKey)
            DebugLog.write("hotkey \(action.rawValue) \(combo.display) status=\(hotKey.status) \(problems[action] ?? "ok")")
        }
        shortcuts.problems = problems
    }

    func perform(_ action: ShortcutAction) {
        DebugLog.write("shortcut \(action.rawValue)")
        switch action {
        case .toggle: toggle()
        case .askAI:
            if model.state == .expanded && model.tab == .ai { close() } else { open(tab: .ai) }
        case .timer: services.timer.toggle()
        case .formatJSON:
            let out = services.devTools.run(.formatJSON, clipboard: services.clipboard)
            let lines = out.text.split(separator: "\n", omittingEmptySubsequences: false).count
            notify(out.ok
                ? Notice(symbol: "curlybraces", tint: .teal, title: "JSON formatted", body: "\(lines) lines copied to the clipboard", kind: .devTools)
                : Notice(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Couldn't format", body: out.text), duration: 2.5)
        }
    }

    /// While Settings records a new shortcut, the next key press with ⌃, ⌥ or ⌘ becomes the binding.
    private func record(_ event: NSEvent, for action: ShortcutAction) {
        if event.keyCode == UInt16(kVK_Escape) {
            services.shortcuts.recording = nil
            return
        }
        guard let combo = KeyCombo(keyCode: event.keyCode, flags: event.modifierFlags,
                                   characters: event.charactersIgnoringModifiers) else {
            NSSound.beep()
            return
        }
        services.shortcuts.set(action, combo)
        services.shortcuts.recording = nil
    }

    /// Lets scripts and other apps drive the island (see scripts/ledge.sh).
    private func installExternalTriggers() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("Ledge.notify"), object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo ?? [:]
            let title = info["title"] as? String ?? "Hello"
            let body = info["body"] as? String ?? ""
            let symbol = info["symbol"] as? String ?? "bell.fill"
            MainActor.assumeIsolated {
                self?.notify(Notice(symbol: symbol, tint: .purple, title: title, body: body, kind: .ai))
            }
        }
        center.addObserver(forName: .init("Ledge.toggle"), object: nil, queue: .main) { [weak self] note in
            let tab = (note.userInfo?["title"] as? String).flatMap { ["home": PanelTab.home, "ai": .ai, "settings": .settings][$0] }
            MainActor.assumeIsolated {
                guard let self else { return }
                if let tab { self.open(tab: tab) } else { self.toggle() }
            }
        }
        center.addObserver(forName: .init("Ledge.ask"), object: nil, queue: .main) { [weak self] note in
            let prompt = note.userInfo?["title"] as? String ?? ""
            MainActor.assumeIsolated {
                guard let self, !prompt.isEmpty else { return }
                self.open(tab: .ai)
                self.services.ai.send(prompt)
            }
        }
        center.addObserver(forName: .init("Ledge.timer"), object: nil, queue: .main) { [weak self] note in
            // Optional seconds, for trying the alarm without waiting: ledge.sh timer 5
            let seconds = (note.userInfo?["title"] as? String).flatMap(Double.init)
            MainActor.assumeIsolated {
                guard let self else { return }
                if let seconds { self.services.timer.set(seconds: seconds); self.services.timer.start() }
                else { self.services.timer.toggle() }
            }
        }
        center.addObserver(forName: .init("Ledge.demo"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.notifyDemo() }
        }
        center.addObserver(forName: .init("Ledge.shortcut"), object: nil, queue: .main) { [weak self] note in
            // Runs what a global shortcut does, by name: ledge.sh shortcut formatJSON
            let action = (note.userInfo?["title"] as? String).flatMap(ShortcutAction.init(rawValue:))
            MainActor.assumeIsolated { if let action { self?.perform(action) } }
        }
        center.addObserver(forName: .init("Ledge.debug"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let hotkeys = ShortcutAction.allCases.map { a in
                    "\(a.rawValue)=\(self.services.shortcuts.combo(a).display)\(self.services.shortcuts.problems[a].map { "!(\($0))" } ?? "")"
                }.joined(separator: ",")
                let line = "state=\(self.model.state) tab=\(self.model.tab) shown=\(self.model.contentShown) "
                    + "timer=\(self.services.timer.label) running=\(self.services.timer.isRunning) hotkeys=[\(hotkeys)] "
                    + "visible=\(self.panel.occlusionState.contains(.visible)) key=\(self.panel.isKeyWindow) "
                    + "ignores=\(self.panel.ignoresMouseEvents) notch=\(self.model.cutout)\n"
                let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Ledge.log")
                if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
                else { try? line.write(to: url, atomically: true, encoding: .utf8) }
            }
        }
        center.addObserver(forName: .init("Ledge.quit"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    // MARK: - Helpers

    private func add(_ monitor: Any?) { if let monitor { monitors.append(monitor) } }

    private func haptic() {
        guard settings.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
