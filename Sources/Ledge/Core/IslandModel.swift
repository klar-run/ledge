import Combine
import SwiftUI

enum IslandState: Equatable {
    case closed        // behind the camera notch (or a slim tab on notchless screens)
    case hover         // cursor is on it: grows a little
    case notification  // drops down with a message, then goes back up
    case drop          // files are being dragged toward it: shows Shelf / AirDrop targets
    case expanded      // the panel

    var rank: Int {
        switch self {
        case .closed: 0
        case .hover: 1
        case .notification, .drop: 2
        case .expanded: 3
        }
    }

    var isOpen: Bool { rank >= 2 }
}

struct Notice: Identifiable, Equatable {
    let id = UUID()
    var symbol: String
    var tint: Color
    var title: String
    var body: String
    var opens: PanelTab? = nil
    var kind: ModuleKind? = nil
}

extension Animation {
    /// Opening: a little overshoot, the Dynamic Island "bounce".
    static let islandOpen = Animation.spring(response: 0.42, dampingFraction: 0.72)
    /// Closing: faster, no overshoot, so it feels like it is pulled back into the notch.
    static let islandClose = Animation.spring(response: 0.34, dampingFraction: 0.95)
    /// Resizing while open (switching tabs, adding modules).
    static let islandMorph = Animation.spring(response: 0.38, dampingFraction: 0.82)
}

/// The camera cutout as macOS reports it. Nothing here assumes a particular shape:
/// a wide notch (MacBook Pro / Air), none at all (M1 13" from 2020, external displays),
/// or whatever smaller cutout future hardware exposes. All of it flows from these numbers.
struct CutoutInfo: Equatable {
    var size: CGSize
    var hasHardwareNotch: Bool
    var screenName: String
}

struct GridRow: Identifiable {
    let id: Int
    let items: [ModuleKind]
    let height: CGFloat
}

@MainActor
final class IslandModel: ObservableObject {
    let settings: AppSettings

    @Published private(set) var state: IslandState = .closed
    @Published private(set) var tab: PanelTab = .home
    @Published private(set) var notice: Notice?
    @Published private(set) var activity: LiveActivity?
    @Published var cutout = CutoutInfo(size: CGSize(width: 190, height: 32), hasHardwareNotch: false, screenName: "")
    @Published var dropTarget: DropZone?
    @Published var aiFocusToken = 0
    @Published var contentShown = false     // drives the staggered card entrance
    /// How far the island is being pulled down by a drag/touch (rubber-banded into the size).
    @Published var pull: CGFloat = 0

    var maxPanelHeight: CGFloat = 700

    var onStateChange: ((IslandState) -> Void)?
    var onTap: (() -> Void)?
    var onQuit: (() -> Void)?
    var onDropFinished: ((DropZone, Int) -> Void)?
    var onPullOpen: (() -> Void)?
    var onSwipeClose: (() -> Void)?

    enum DropZone { case shelf, airdrop }

    private var settingsObserver: AnyCancellable?

    init(settings: AppSettings) {
        self.settings = settings
        // Module changes alter the panel size, so re-render whenever settings change.
        settingsObserver = settings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: Transitions

    func set(_ new: IslandState, _ why: String = #function, line: Int = #line, file: String = #fileID) {
        guard new != state else { return }
        DebugLog.write("set \(state) -> \(new)  from \(file):\(line) \(why)")
        let animation: Animation = new.rank > state.rank ? .islandOpen : .islandClose
        withAnimation(animation) { state = new }
        onStateChange?(new)
    }

    func show(_ n: Notice) {
        withAnimation(.islandOpen) { notice = n }
        set(.notification)
    }

    func select(_ t: PanelTab) {
        guard t != tab else { return }
        withAnimation(.islandMorph) { tab = t }
        if t == .ai { aiFocusToken += 1 }
    }

    func setActivity(_ a: LiveActivity?) {
        guard a != activity else { return }
        withAnimation(state == .closed ? .islandOpen : .islandMorph) { activity = a }
    }

    // MARK: Geometry

    var notch: CGSize { cutout.size }
    var usesGlass: Bool { settings.material == .glass }

    /// Rubber band: follows the finger at first, then resists (max ~56 pt).
    private var stretch: CGFloat { 56 * (1 - exp(-pull / 110)) }
    var hidesWhenIdle: Bool { !cutout.hasHardwareNotch && settings.notchlessStyle == .hidden }
    let earWidth: CGFloat = 74
    var panelWidth: CGFloat { max(640, notch.width + 420) }
    /// Visible padding between the island's edge and its content (sides and bottom alike).
    let edge: CGFloat = 12
    /// Gap between cards.
    let gridGap: CGFloat = 10
    /// The panel's side walls are inset by the top shoulders, so horizontal content insets
    /// = shoulder width + visible padding. Card corners = outer corner − edge (concentric).
    var contentInset: CGFloat { 18 + edge }
    var cardRadius: CGFloat { 30 - edge }

    /// Total size of the island for a state (width includes the top shoulders).
    func size(for s: IslandState) -> CGSize {
        var base = baseSize(for: s)
        if s != .expanded && s != .drop && pull > 0 {
            base.width += stretch * 0.8
            base.height = max(base.height, notch.height) + stretch
        }
        return base
    }

    private func baseSize(for s: IslandState) -> CGSize {
        switch s {
        case .closed:
            if activity != nil { return CGSize(width: notch.width + 2 * earWidth, height: notch.height) }
            return hidesWhenIdle ? CGSize(width: notch.width, height: 0) : notch
        case .hover:
            let base = activity != nil ? notch.width + 2 * earWidth : notch.width
            return CGSize(width: base + 28, height: notch.height + 6)
        case .notification:
            return CGSize(width: max(440, notch.width + 220), height: notch.height + 72)
        case .drop:
            return CGSize(width: max(480, notch.width + 260), height: notch.height + 118)
        case .expanded:
            return CGSize(width: panelWidth, height: min(maxPanelHeight, notch.height + bodyHeight(for: tab)))
        }
    }

    func bodyHeight(for t: PanelTab) -> CGFloat {
        switch t {
        case .home:
            let rows = homeRows()
            guard !rows.isEmpty else { return 96 }
            return 8 + rows.map(\.height).reduce(0, +) + gridGap * CGFloat(rows.count - 1) + edge
        case .ai: return 392
        case .settings: return 560
        }
    }

    /// Packs enabled modules into a 2-column grid: full-width modules get a row each,
    /// half-width ones pair up; a leftover half stretches to full width.
    func homeRows() -> [GridRow] {
        var rows: [GridRow] = []
        var pending: ModuleKind?
        func push(_ items: [ModuleKind]) {
            rows.append(GridRow(id: rows.count, items: items, height: items.map(\.height).max() ?? 0))
        }
        for m in settings.enabledModules {
            if m.span == 2 {
                if let p = pending { push([p]); pending = nil }
                push([m])
            } else if let p = pending {
                push([p, m]); pending = nil
            } else {
                pending = m
            }
        }
        if let p = pending { push([p]) }
        return rows
    }

    var topRadius: CGFloat {
        switch state {
        case .closed: 6
        case .hover: 8
        case .notification, .drop: 16
        case .expanded: 18
        }
    }

    var bottomRadius: CGFloat {
        switch state {
        // Rounded to the cutout's own height, so a small or round cutout gets a pill.
        case .closed: min(10, notch.height * 0.4)
        case .hover: 14
        case .notification, .drop: 26
        case .expanded: 30
        }
    }
}
