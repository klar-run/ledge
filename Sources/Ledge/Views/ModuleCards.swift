import SwiftUI
import UniformTypeIdentifiers

struct ModuleCard: View {
    let kind: ModuleKind
    let model: IslandModel
    let services: Services

    var body: some View {
        switch kind {
        case .ai: AskBar(model: model, ai: services.ai, clipboard: services.clipboard)
        case .devTools: DevToolsCard(tools: services.devTools, clipboard: services.clipboard)
        case .nowPlaying: NowPlayingCard(player: services.nowPlaying)
        case .timer: TimerCard(timer: services.timer)
        case .calendar: CalendarCard(calendar: services.calendar)
        case .clipboard: ClipboardCard(clipboard: services.clipboard)
        case .shelf: ShelfCard(shelf: services.shelf)
        case .notes: NotesCard(notes: services.notes)
        case .system: SystemCard(system: services.system, clipboard: services.clipboard)
        }
    }
}

// MARK: - Ask bar (AI on the home grid)

private struct AskBar: View {
    @Environment(\.palette) private var palette
    private var shortcutHint: String { Shortcuts.current?.combo(.askAI).display ?? "" }
    let model: IslandModel
    @ObservedObject var ai: AIService
    let clipboard: ClipboardService
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button { model.select(.ai) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(LinearGradient(colors: Palette.intelligence, startPoint: .leading, endPoint: .trailing)).font(.system(size: 14, weight: .bold))
                    Text(ai.isRunning ? "Thinking…" : "Ask anything…")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(hovering ? 0.8 : 0.5))
                    Spacer()
                    Text(shortcutHint).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.3))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            Chip(label: "Summarize clipboard", symbol: "doc.on.clipboard") {
                guard let clip = clipboard.current, !clip.isEmpty else { return }
                model.select(.ai)
                ai.run(.summarize, on: clip)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
        .background(CardSurface(tint: palette.tint(.ai), radius: model.cardRadius).opacity(hovering ? 1 : 0.85))
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

// MARK: - Dev Tools

private struct DevToolsCard: View {
    @ObservedObject var tools: DevToolsService
    let clipboard: ClipboardService
    @Environment(\.palette) private var palette

    var body: some View {
        Card(kind: .devTools, trailing: {
            Text("Result goes to the clipboard").font(.system(size: 10)).foregroundStyle(.white.opacity(0.3))
        }) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach([Array(DevTool.allCases.prefix(5)), Array(DevTool.allCases.dropFirst(5))], id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row) { tool in
                            Chip(label: tool.label, symbol: tool.symbol,
                                 active: tools.last?.tool == tool && tools.last?.ok == true,
                                 tint: palette.tint(.devTools), fill: palette.gradient(.devTools)) {
                                withAnimation(.snappy) { _ = tools.run(tool, clipboard: clipboard) }
                            }
                        }
                    }
                }
                outcome
            }
        }
    }

    @ViewBuilder private var outcome: some View {
        if let last = tools.last {
            HStack(spacing: 6) {
                Image(systemName: last.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(last.ok ? AnyShapeStyle(palette.gradient(.devTools)) : AnyShapeStyle(.orange))
                Text(last.text.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(last.ok ? 0.75 : 0.6))
                    .lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 10, weight: .bold))
            .id(last.text)
            .transition(.opacity)
        } else {
            Text("Copy JSON, a token or a timestamp, then tap a tool. \(Shortcuts.current?.combo(.formatJSON).display ?? "") formats JSON from anywhere.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
        }
    }
}

// MARK: - Now Playing

private struct NowPlayingCard: View {
    @ObservedObject var player: NowPlayingService
    @Environment(\.palette) private var palette

    var body: some View {
        Card(kind: .nowPlaying, trailing: { Waveform(playing: player.isPlaying, color: palette.tint(.nowPlaying), bars: 5) }) {
            if let title = player.title {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.gradient(.nowPlaying))
                        .shadow(color: palette.tint(.nowPlaying).opacity(player.isPlaying ? 0.55 : 0), radius: 10)
                        .frame(width: 44, height: 44)
                        .overlay(Image(systemName: "music.note").font(.system(size: 18, weight: .bold)).foregroundStyle(.white))
                        .scaleEffect(player.isPlaying ? 1 : 0.9)
                        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: player.isPlaying)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(player.artist ?? player.player?.rawValue ?? "").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    IconButton(symbol: "backward.fill", size: 28) { player.previous() }
                    IconButton(symbol: player.isPlaying ? "pause.fill" : "play.fill", size: 36, tint: palette.tint(.nowPlaying), fill: palette.gradient(.nowPlaying)) { player.playPause() }
                    IconButton(symbol: "forward.fill", size: 28) { player.next() }
                }
                .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
                Text("Play something in Music or Spotify")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                IconButton(symbol: "play.fill", size: 34, tint: palette.tint(.nowPlaying), fill: palette.gradient(.nowPlaying)) { player.playPause() }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Timer (modeled on the iPhone timer Live Activity and the Clock app)

private struct TimerCard: View {
    @ObservedObject var timer: TimerService
    @Environment(\.palette) private var palette
    private var orange: Color { palette.tint(.timer) }
    private let presets = [5, 15, 25, 45]

    var body: some View {
        Card(kind: .timer) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        // The time is the hero: large rounded digits, orange while active.
                        Text(timer.label)
                            .font(.system(size: 34, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(timer.isActive ? orange : .white)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: timer.label)
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 0)
                    if timer.isActive {
                        RoundControl(symbol: "xmark", color: .white, help: "Cancel") { timer.reset() }
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                    RoundControl(symbol: timer.isRunning ? "pause.fill" : "play.fill", color: orange,
                                 help: (timer.isRunning ? "Pause  " : "Start  ") + (Shortcuts.current?.combo(.timer).display ?? "")) { timer.toggle() }
                }

                if timer.isActive {
                    ProgressLine(progress: timer.progress, color: orange)
                        .transition(.opacity)
                } else {
                    // Durations as quiet text, the selected one in orange (no pills).
                    HStack(spacing: 14) {
                        ForEach(presets, id: \.self) { m in
                            let selected = Int(timer.duration / 60) == m
                            Button { timer.set(minutes: m) } label: {
                                Text("\(m)")
                                    .font(.system(size: 13, weight: selected ? .semibold : .regular, design: .rounded))
                                    .foregroundStyle(selected ? orange : .white.opacity(0.5))
                                    .frame(minWidth: 18)
                                    .contentShape(Rectangle().inset(by: -6))
                            }
                            .buttonStyle(.plain)
                        }
                        Text("min").font(.system(size: 11)).foregroundStyle(.white.opacity(0.35))
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .animation(.snappy(duration: 0.3), value: timer.isActive)
        }
    }

    private var subtitle: String {
        if timer.justFinished { return "Time's up" }
        if timer.isRunning, let end = timer.endDate {
            return "Ends \(end.formatted(date: .omitted, time: .shortened))"
        }
        if timer.isPaused { return "Paused" }
        return "Focus"
    }
}

/// Apple's Live Activity control: a tinted circle with a colored glyph.
private struct RoundControl: View {
    let symbol: String
    let color: Color
    var help = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(color)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 38, height: 38)
                .background(Circle().fill(color.opacity(0.2)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .help(help)
    }
}

private struct ProgressLine: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(color).frame(width: max(4, geo.size.width * progress))
            }
        }
        .frame(height: 4)
        .animation(.linear(duration: 1), value: progress)
    }
}

// MARK: - Calendar

private struct CalendarCard: View {
    @ObservedObject var calendar: CalendarService
    @Environment(\.palette) private var palette

    var body: some View {
        Card(kind: .calendar) {
            if !calendar.authorized {
                Spacer(minLength: 0)
                Text(calendar.denied ? "Calendar access is off" : "See what's next, get a heads-up")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                Chip(label: calendar.denied ? "Open Privacy Settings" : "Allow Calendar", symbol: "calendar.badge.checkmark", active: true, tint: palette.tint(.calendar), fill: palette.gradient(.calendar)) {
                    if calendar.denied {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    } else {
                        calendar.requestAccess()
                    }
                }
                Spacer(minLength: 0)
            } else if calendar.events.isEmpty {
                Spacer(minLength: 0)
                Label("Nothing else today", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(calendar.events.prefix(3)) { e in
                        HStack(spacing: 8) {
                            Capsule().fill(e.color).frame(width: 3, height: 24)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(e.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(when(e)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                            }
                        }
                    }
                }
            }
        }
    }

    private func when(_ e: CalendarService.Item) -> String {
        if e.isAllDay { return "All day" }
        let now = Date()
        if e.start <= now { return "Now · until \(e.end.formatted(date: .omitted, time: .shortened))" }
        let mins = Int(e.start.timeIntervalSince(now) / 60)
        let time = e.start.formatted(date: .omitted, time: .shortened)
        return mins < 60 ? "\(time) · in \(mins) min" : time
    }
}

// MARK: - Clipboard

private struct ClipboardCard: View {
    @ObservedObject var clipboard: ClipboardService
    @State private var copied: String?

    var body: some View {
        Card(kind: .clipboard, trailing: {
            if !clipboard.items.isEmpty {
                Button { clipboard.clear() } label: {
                    Image(systemName: "trash").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                }.buttonStyle(.plain).help("Forget history")
            }
        }) {
            if clipboard.items.isEmpty {
                Spacer(minLength: 0)
                Text("Copy some text, it shows up here").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 2) {
                    ForEach(clipboard.items.prefix(4), id: \.self) { item in
                        ClipRow(text: item, copied: copied == item) {
                            clipboard.copy(item)
                            withAnimation(.snappy) { copied = item }
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.2))
                                withAnimation(.snappy) { if copied == item { copied = nil } }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ClipRow: View {
    let text: String
    let copied: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(text.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(copied ? .green : .white.opacity(hovering ? 0.6 : 0))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hovering ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Shelf

private struct ShelfCard: View {
    @ObservedObject var shelf: ShelfService
    @Environment(\.palette) private var palette
    @State private var targeted = false

    var body: some View {
        Card(kind: .shelf, trailing: {
            if !shelf.files.isEmpty {
                HStack(spacing: 8) {
                    Button { ShelfService.airDrop(shelf.files) } label: {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 10, weight: .bold)).foregroundStyle(palette.gradient(.shelf))
                    }.buttonStyle(.plain).help("AirDrop all")
                    Button { shelf.clear() } label: {
                        Image(systemName: "trash").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                    }.buttonStyle(.plain).help("Clear shelf")
                }
            }
        }) {
            if shelf.files.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.down.doc").font(.system(size: 20)).foregroundStyle(palette.gradient(.shelf))
                    Text("Drag files onto the notch").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).strokeBorder(targeted ? palette.tint(.shelf) : .white.opacity(0.15), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.files, id: \.self) { url in
                            FileTile(url: url, shelf: shelf)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadFileURLs(providers) { shelf.add($0) }
            return true
        }
    }
}

private struct FileTile: View {
    let url: URL
    let shelf: ShelfService
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: ShelfService.icon(for: url))
                .resizable().frame(width: 40, height: 40)
                .scaleEffect(hovering ? 1.08 : 1)
            Text(url.lastPathComponent)
                .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 58)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(hovering ? 0.1 : 0)))
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hovering = h } }
        .onTapGesture(count: 2) { shelf.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { shelf.open(url) }
            Button("Show in Finder") { shelf.reveal(url) }
            Button("AirDrop") { ShelfService.airDrop([url]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
        .help("Double-click to open, drag out to move it")
    }
}

// MARK: - Notes

private struct NotesCard: View {
    @ObservedObject var notes: NotesStore

    var body: some View {
        Card(kind: .notes) {
            TextEditor(text: $notes.text)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.9))
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if notes.text.isEmpty {
                        Text("Jot something down…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.3))
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
        }
    }
}

// MARK: - System

private struct SystemCard: View {
    @ObservedObject var system: SystemService
    @Environment(\.palette) private var palette
    let clipboard: ClipboardService

    var body: some View {
        Card(kind: .system) {
            VStack(spacing: 4) {
                row(symbol: system.isCharging ? "bolt.fill" : "battery.75", tint: palette.colors(.system)[0],
                    title: system.batteryLevel.map { "Battery \($0)%" } ?? "Power adapter",
                    detail: system.isCharging ? "Charging" : (system.onAC ? "Plugged in" : "On battery")) { EmptyView() }
                row(symbol: "cup.and.saucer.fill", tint: Color(hex: 0xE0A36B), title: "Keep awake",
                    detail: system.keepAwake ? "Display stays on" : "Off") {
                    Toggle("", isOn: Binding(get: { system.keepAwake }, set: { _ in system.toggleKeepAwake() }))
                        .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(palette.tint(.system))
                }
                row(symbol: "eyedropper", tint: palette.colors(.system)[1], title: "Pick color",
                    detail: system.lastColor.map { "\($0) copied" } ?? "Copies hex") {
                    IconButton(symbol: "eyedropper.halffull", size: 22) {
                        system.pickColor { clipboard.copy($0) }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func row<Accessory: View>(symbol: String, tint: Color, title: String, detail: String,
                                      @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tint).frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 0)
            accessory()
        }
    }
}
