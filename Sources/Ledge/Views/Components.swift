import SwiftUI
import UniformTypeIdentifiers

/// Every service the views need, created once by the controller.
@MainActor
final class Services {
    let settings: AppSettings
    let ai: AIService
    let clipboard = ClipboardService()
    let shelf = ShelfService()
    let timer = TimerService()
    let nowPlaying = NowPlayingService()
    let calendar = CalendarService()
    let system = SystemService()
    let notes = NotesStore()
    let devTools = DevToolsService()
    let shortcuts = Shortcuts()

    init(settings: AppSettings) {
        self.settings = settings
        ai = AIService(settings: settings)
        Shortcuts.current = shortcuts
    }
}

// MARK: - Content transition: blur + scale + fade

/// Insertion waits briefly so the shape grows first and the content then fades in.
/// Removal is fast so the content is gone before the shape shrinks back into the notch.
struct BlurFade: ViewModifier {
    var progress: Double   // 0 = hidden, 1 = shown
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 12)
            .scaleEffect(0.92 + 0.08 * progress, anchor: .top)
    }
}

extension AnyTransition {
    static var islandContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurFade(progress: 0), identity: BlurFade(progress: 1))
                .animation(.spring(response: 0.38, dampingFraction: 0.86).delay(0.09)),
            removal: .modifier(active: BlurFade(progress: 0), identity: BlurFade(progress: 1))
                .animation(.easeIn(duration: 0.12))
        )
    }
}

extension View {
    func frame(size: CGSize, alignment: Alignment = .top) -> some View {
        frame(width: size.width, height: size.height, alignment: alignment)
    }

    /// Staggered entrance driven by one flag: item `index` starts a bit after the previous one.
    func staggered(_ shown: Bool, index: Int) -> some View {
        opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : -10)
            .blur(radius: shown ? 0 : 6)
            .animation(.spring(response: 0.42, dampingFraction: 0.84).delay(0.08 + Double(index) * 0.04), value: shown)
    }
}

// MARK: - Card

struct Card<Trailing: View, Content: View>: View {
    let kind: ModuleKind
    @Environment(\.palette) private var palette
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.gradient(kind))
                Text(kind.title.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.45))
                Spacer(minLength: 0)
                trailing
            }
            content
        }
        .padding(12)
        // minHeight 0: the card takes exactly the row's height instead of growing with its content,
        // so cards in a row always line up.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(CardSurface(tint: palette.tint(kind)))
    }
}

/// Card surface: a faint fill, a hint of the module's color in one corner, and a light top edge.
/// Reads as layered glass without stacking real glass on glass (which Apple advises against).
struct CardSurface: View {
    var tint: Color = .white
    var radius: CGFloat = 18

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(.white.opacity(0.07))
            .overlay(shape.fill(RadialGradient(colors: [tint.opacity(0.16), .clear],
                                               center: .topLeading, startRadius: 0, endRadius: 180)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension Card where Trailing == EmptyView {
    init(kind: ModuleKind, @ViewBuilder content: () -> Content) {
        self.init(kind: kind, trailing: { EmptyView() }, content: content)
    }
}

// MARK: - Buttons

/// Round icon button with a press effect.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 28
    var tint: Color = .white
    var filled = false
    var fill: LinearGradient? = nil      // gradient fill for primary buttons
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(fill != nil ? .white : (filled ? .black : tint))
                .frame(width: size, height: size)
                .background(Circle().fill(background))
                .overlay(Circle().strokeBorder(.white.opacity(fill != nil ? 0.25 : 0.08), lineWidth: 0.8))
                .shadow(color: fill != nil ? tint.opacity(0.5) : .clear, radius: 8, y: 2)
                .contentShape(Circle().inset(by: -6))     // larger hit area for touch
        }
        .buttonStyle(PressStyle())
        .help(help)
    }
}

extension IconButton {
    private var background: AnyShapeStyle {
        if let fill { return AnyShapeStyle(fill) }
        return filled ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.1))
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct Chip: View {
    let label: String
    var symbol: String?
    var active = false
    var tint: Color = .white
    var fill: LinearGradient? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
                Text(label).font(.system(size: 11, weight: .semibold))
            }
            .fixedSize()
            .foregroundStyle(active ? (fill != nil ? .white : .black) : .white.opacity(0.85))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(chipBackground))
            .overlay(Capsule().strokeBorder(.white.opacity(active ? 0.2 : 0.08), lineWidth: 0.8))
            .contentShape(Capsule().inset(by: -4))
        }
        .buttonStyle(PressStyle())
    }
}

extension Chip {
    private var chipBackground: AnyShapeStyle {
        guard active else { return AnyShapeStyle(.white.opacity(0.1)) }
        if let fill { return AnyShapeStyle(fill) }
        return AnyShapeStyle(tint)
    }
}

// MARK: - Live waveform (Now Playing)

struct Waveform: View {
    var playing: Bool
    var color: Color = .pink
    var bars = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<bars, id: \.self) { i in
                    let phase = sin(t * (5 + Double(i) * 1.7) + Double(i) * 1.3)
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: playing ? 5 + 9 * CGFloat((phase + 1) / 2) : 3)
                }
            }
            .frame(height: 14)
        }
    }
}

/// Three pulsing dots ("thinking…").
struct PulseDots: View {
    var color: Color = .purple
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                        .opacity(0.35 + 0.65 * (sin(t * 6 - Double(i) * 0.8) + 1) / 2)
                }
            }
        }
    }
}

extension String {
    /// Collapses line breaks and runs of spaces, for one-line previews of copied text.
    var oneLine: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

// MARK: - Drag & drop helper

func loadFileURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var urls: [URL] = []
    for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url { lock.lock(); urls.append(url); lock.unlock() }
            group.leave()
        }
    }
    group.notify(queue: .main) { MainActor.assumeIsolated { completion(urls) } }
}
