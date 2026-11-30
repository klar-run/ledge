import AppKit
import Testing
@testable import Ledge

@MainActor
@Suite struct IslandModelTests {
    private func makeModel(_ modules: [ModuleKind]? = nil) -> IslandModel {
        let name = "ledge-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        let settings = AppSettings(defaults: d)
        if let modules { settings.enabledModules = modules }
        let model = IslandModel(settings: settings)
        model.cutout = CutoutInfo(size: CGSize(width: 185, height: 32), hasHardwareNotch: true, screenName: "Test")
        return model
    }

    @Test func defaultLayoutLeadsWithDeveloperModules() {
        let model = makeModel()
        #expect(model.settings.enabledModules.prefix(2) == [.ai, .devTools])
    }

    @Test func packsHalfWidthModulesInPairs() {
        let model = makeModel([.ai, .timer, .clipboard, .devTools, .system])
        let rows = model.homeRows().map(\.items)
        // ai is full width; timer+clipboard pair; devTools full width; system alone stretches.
        #expect(rows == [[.ai], [.timer, .clipboard], [.devTools], [.system]])
    }

    @Test func leftoverHalfIsFlushedBeforeAFullWidthModule() {
        let model = makeModel([.timer, .ai, .clipboard])
        #expect(model.homeRows().map(\.items) == [[.timer], [.ai], [.clipboard]])
    }

    @Test func panelHeightFollowsTheModules() {
        let small = makeModel([.ai])
        let big = makeModel([.ai, .devTools, .timer, .clipboard])
        #expect(big.bodyHeight(for: .home) > small.bodyHeight(for: .home))
        let empty = makeModel([])
        #expect(empty.bodyHeight(for: .home) == 96)
    }

    @Test func statesGrowInOrder() {
        let model = makeModel()
        let closed = model.size(for: .closed)
        let hover = model.size(for: .hover)
        let note = model.size(for: .notification)
        let open = model.size(for: .expanded)
        #expect(closed == CGSize(width: 185, height: 32))          // exactly the notch: invisible
        #expect(hover.width > closed.width && hover.height > closed.height)
        #expect(note.height > hover.height)
        #expect(open.height > note.height && open.width >= note.width)
    }

    @Test func expandedHeightIsCapped() {
        let model = makeModel(ModuleKind.allCases)
        model.maxPanelHeight = 300
        #expect(model.size(for: .expanded).height == 300)
    }

    @Test func liveActivityWidensTheClosedIsland() {
        let model = makeModel()
        model.setActivity(.timer)
        #expect(model.size(for: .closed).width == 185 + 2 * model.earWidth)
        model.setActivity(nil)
        #expect(model.size(for: .closed).width == 185)
    }

    @Test func notchlessHiddenStyleCollapsesToZero() {
        let model = makeModel()
        model.cutout = CutoutInfo(size: CGSize(width: 200, height: 24), hasHardwareNotch: false, screenName: "External")
        model.settings.notchlessStyle = .hidden
        #expect(model.size(for: .closed).height == 0)
        #expect(model.size(for: .hover).height > 0)               // still reachable by hovering
    }

    @Test func transitionsReportEachChangeOnce() {
        let model = makeModel()
        var seen: [IslandState] = []
        model.onStateChange = { seen.append($0) }
        model.set(.hover)
        model.set(.hover)                                          // no-op
        model.set(.expanded)
        model.set(.closed)
        model.show(Notice(symbol: "bell", tint: .blue, title: "Hi", body: ""))
        #expect(seen == [.hover, .expanded, .closed, .notification])
        #expect(model.notice?.title == "Hi")
    }

    @Test func tabsChangeTheAITokenOnlyForAI() {
        let model = makeModel()
        let before = model.aiFocusToken
        model.select(.settings)
        #expect(model.aiFocusToken == before)
        model.select(.ai)
        #expect(model.aiFocusToken == before + 1)
        #expect(model.bodyHeight(for: .settings) > model.bodyHeight(for: .ai))
    }

    @Test func pullStretchesTheClosedIslandButNotThePanel() {
        let model = makeModel()
        let closed = model.size(for: .closed)
        let open = model.size(for: .expanded)
        model.pull = 200
        #expect(model.size(for: .closed).height > closed.height)
        #expect(model.size(for: .closed).height < closed.height + 57)   // rubber band tops out
        #expect(model.size(for: .expanded) == open)
    }
}

@MainActor
@Suite struct SettingsAndServicesTests {
    @Test func modulesToggleAndReorder() {
        let name = "ledge-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        let s = AppSettings(defaults: d)
        s.enabledModules = [.ai, .timer]
        s.toggle(.notes)
        #expect(s.enabledModules == [.ai, .timer, .notes])
        s.toggle(.ai)
        #expect(s.enabledModules == [.timer, .notes])
        s.move(.notes, by: -1)
        #expect(s.enabledModules == [.notes, .timer])
        s.move(.notes, by: -1)                                       // already first
        #expect(s.enabledModules == [.notes, .timer])
        #expect(AppSettings(defaults: d).enabledModules == [.notes, .timer])   // saved
        s.apply(ModuleSet.all.first { $0.id == "Developer" }!)
        #expect(s.enabledModules.contains(.devTools))
    }

    @Test func clipboardHistorySkipsPasswordsAndDuplicates() {
        let pb = NSPasteboard(name: .init("ledge-tests-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let clip = ClipboardService(pasteboard: pb)

        pb.clearContents(); pb.setString("one", forType: .string); clip.poll()
        pb.clearContents(); pb.setString("two", forType: .string); clip.poll()
        pb.clearContents(); pb.setString("one", forType: .string); clip.poll()
        #expect(clip.items == ["one", "two"])

        pb.clearContents()
        pb.declareTypes([.string, .init("org.nspasteboard.ConcealedType")], owner: nil)
        pb.setString("hunter2", forType: .string)
        clip.poll()
        #expect(!clip.items.contains("hunter2"))
    }

    @Test func nowPlayingIgnoresAPauseFromTheOtherPlayer() {
        let np = NowPlayingService()
        np.update(.spotify, state: "Playing", title: "Song", artist: "Band")
        np.update(.music, state: "Paused", title: "Other", artist: nil)
        #expect(np.isPlaying)
        #expect(np.player == .spotify)
        #expect(np.title == "Song")
        np.update(.spotify, state: "Stopped", title: nil, artist: nil)
        #expect(!np.isPlaying)
        #expect(np.title == nil)
    }
}
