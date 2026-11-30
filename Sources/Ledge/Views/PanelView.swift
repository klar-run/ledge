import SwiftUI

/// The expanded island: a header in the two "ears" beside the camera, then the current tab.
/// Each tab has its own height, so switching tabs morphs the island with a spring.
struct PanelView: View {
    @ObservedObject var model: IslandModel
    let services: Services

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(model: model, system: services.system)
                .frame(height: model.notch.height)
            ZStack(alignment: .top) {
                switch model.tab {
                case .home:
                    HomeGrid(model: model, services: services).transition(.islandContent)
                case .ai:
                    AIView(model: model, ai: services.ai, clipboard: services.clipboard, settings: services.settings)
                        .transition(.islandContent)
                case .settings:
                    SettingsView(model: model, settings: services.settings, ai: services.ai, shortcuts: services.shortcuts)
                        .transition(.islandContent)
                }
            }
            .frame(height: model.bodyHeight(for: model.tab), alignment: .top)
            Spacer(minLength: 0)
        }
        .onAppear { model.contentShown = true }
        .onDisappear { model.contentShown = false }
    }
}

// MARK: - Header (lives beside the camera)

private struct PanelHeader: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var system: SystemService

    var body: some View {
        HStack(spacing: 0) {
            // Left ear: tabs
            HStack(spacing: 4) {
                ForEach(PanelTab.allCases, id: \.self) { tab in
                    Button { model.select(tab) } label: {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(model.tab == tab ? .black : .white.opacity(0.6))
                            .frame(width: 30, height: 22)
                            .background {
                                if model.tab == tab {
                                    Capsule().fill(.white)
                                        .matchedGeometryEffect(id: "tab", in: tabNamespace)
                                }
                            }
                    }
                    .buttonStyle(PressStyle())
                    .help(["Home  ⌘1", "Ask AI  ⌘2", "Settings  ⌘3"][tab.rawValue])
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: model.tab)
            Spacer(minLength: model.notch.width + 16)
            // Right ear: battery, clock, quit
            HStack(spacing: 10) {
                if let level = system.batteryLevel {
                    HStack(spacing: 3) {
                        Image(systemName: system.isCharging ? "battery.100.bolt" : batterySymbol(level))
                            .foregroundStyle(level <= 20 && !system.onAC ? .red : .white.opacity(0.7))
                        Text("\(level)%").monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                }
                TimelineView(.everyMinute) { ctx in
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                }
                IconButton(symbol: "power", size: 22, tint: .white.opacity(0.7), help: "Quit Ledge") { model.onQuit?() }
            }
        }
        .padding(.horizontal, model.contentInset)
        .contentShape(Rectangle())
        // Swipe up on the header to put the island away (touch screens, trackpad drag).
        .gesture(DragGesture(minimumDistance: 10).onEnded { v in
            if v.translation.height < -24 || v.predictedEndTranslation.height < -80 { model.onSwipeClose?() }
        })
    }

    @Namespace private var tabNamespace

    private func batterySymbol(_ level: Int) -> String {
        switch level {
        case ..<13: "battery.0"
        case ..<38: "battery.25"
        case ..<63: "battery.50"
        case ..<88: "battery.75"
        default: "battery.100"
        }
    }
}

// MARK: - Home grid

private struct HomeGrid: View {
    @ObservedObject var model: IslandModel
    let services: Services

    var body: some View {
        let rows = model.homeRows()
        VStack(spacing: model.gridGap) {
            if rows.isEmpty {
                VStack(spacing: 8) {
                    Text("Your island is empty").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Chip(label: "Pick modules in Settings", symbol: "gearshape.fill") { model.select(.settings) }
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            }
            ForEach(rows) { row in
                HStack(spacing: model.gridGap) {
                    ForEach(row.items) { kind in
                        ModuleCard(kind: kind, model: model, services: services)
                            .frame(maxWidth: .infinity)
                            .frame(height: row.height)
                            .staggered(model.contentShown, index: row.id)
                    }
                }
            }
        }
        .padding(.horizontal, model.contentInset)
        .padding(.top, 8)
        .animation(.islandMorph, value: model.settings.enabledModules)
    }
}
