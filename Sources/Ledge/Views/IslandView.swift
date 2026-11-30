import SwiftUI
import UniformTypeIdentifiers

struct IslandView: View {
    @ObservedObject var model: IslandModel
    let services: Services

    var body: some View {
        let size = model.size(for: model.state)
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)

        ZStack(alignment: .top) {
            IslandBackground(model: model, shape: shape)
            content
            AIGlow(ai: services.ai, shape: shape)
        }
        // Size and radii change inside withAnimation(.spring), so the shape morphs smoothly.
        .frame(width: size.width, height: size.height, alignment: .top)
        // Content is laid out at its *final* size and revealed by the growing clip.
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture { model.onTap?() }
        // Pull down to open: works with a trackpad drag and with a finger on a touch screen.
        .gesture(pullGesture, including: model.state == .expanded ? .subviews : .all)
        .shadow(color: .black.opacity(model.state.isOpen ? 0.5 : 0), radius: 22, y: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .environment(\.palette, Palette(mode: model.settings.accentMode))
    }

    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in model.pull = max(0, v.translation.height) }
            .onEnded { v in
                let open = v.translation.height > 36 || v.predictedEndTranslation.height > 110
                withAnimation(.islandOpen) { model.pull = 0 }
                if open { model.onPullOpen?() }
            }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .closed, .hover:
            if let activity = model.activity {
                CompactActivity(activity: activity, model: model, services: services)
                    .frame(size: model.size(for: .closed), alignment: .center)
                    .transition(.islandContent)
            }
        case .notification:
            if let notice = model.notice {
                NoticeView(notice: notice, model: model)
                    .frame(size: model.size(for: .notification))
                    .id(notice.id)               // a new notice gets a new view, so it cross-fades
                    .transition(.islandContent)
            }
        case .drop:
            DropTargets(model: model, services: services)
                .frame(size: model.size(for: .drop))
                .transition(.islandContent)
        case .expanded:
            PanelView(model: model, services: services)
                .frame(size: model.size(for: .expanded))
                .transition(.islandContent)
        }
    }
}

// MARK: - Material: black (blends with the notch) or Liquid Glass

private struct IslandBackground: View {
    @ObservedObject var model: IslandModel
    let shape: NotchShape

    var body: some View {
        // Closed and hovering stay pure black so the island is indistinguishable from the camera notch.
        let glass = model.usesGlass && model.state.isOpen
        ZStack(alignment: .top) {
            if model.usesGlass {
                GlassLayer(shape: shape, tint: model.settings.glassTint)
            }
            shape.fill(Color.black).opacity(glass ? 0 : 1)
            if glass {
                if model.cutout.hasHardwareNotch {
                    // A black band behind the camera, fading into the glass, so the open island
                    // still melts into the hardware notch.
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.6),
                        .init(color: .black.opacity(0), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: model.notch.height + 22)
                    .transition(.opacity)
                }
                // Specular rim: the thin light edge that makes glass read as glass.
                shape.stroke(LinearGradient(colors: [.white.opacity(0.0), .white.opacity(0.22)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: glass)
    }
}

private struct GlassLayer: View {
    let shape: NotchShape
    let tint: Double

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular.tint(.black.opacity(0.15 + tint * 0.7)), in: shape)
        } else {
            VisualEffectBlur().clipShape(shape).overlay(shape.fill(.black.opacity(0.2 + tint * 0.6)))
        }
    }
}

/// While the AI works, a rotating spectrum glow runs along the island's edge.
private struct AIGlow: View {
    @ObservedObject var ai: AIService
    let shape: NotchShape

    var body: some View {
        ZStack {
            if ai.isRunning {
                TimelineView(.animation) { ctx in
                    let angle = Angle.degrees(ctx.date.timeIntervalSinceReferenceDate * 140)
                    let g = AngularGradient(colors: Palette.intelligence + [Palette.intelligence[0]],
                                            center: .center, angle: angle)
                    ZStack {
                        shape.stroke(g, lineWidth: 8).blur(radius: 8)
                        shape.stroke(g, lineWidth: 1.6)
                    }
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.4), value: ai.isRunning)
    }
}

// MARK: - Compact Live Activity (left and right of the camera)

private struct CompactActivity: View {
    let activity: LiveActivity
    let model: IslandModel
    let services: Services
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: model.earWidth)
            Color.clear.frame(width: model.notch.width)
            right.frame(width: model.earWidth)
        }
        .frame(height: model.notch.height)
    }

    @ViewBuilder private var left: some View {
        switch activity {
        case .charging:
            Image(systemName: "bolt.fill").foregroundStyle(.green).font(.system(size: 13, weight: .bold))
        case .ai:
            Image(systemName: "sparkles").foregroundStyle(palette.gradient(.ai)).font(.system(size: 13, weight: .bold))
                .symbolEffect(.pulse)
        case .timer:
            TimerRing(timer: services.timer, color: palette.tint(.timer))
        case .music:
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.gradient(.nowPlaying))
                .frame(width: 20, height: 20)
                .overlay(Image(systemName: "music.note").font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
        }
    }

    @ViewBuilder private var right: some View {
        switch activity {
        case .charging: ChargeLabel(system: services.system)
        case .ai: PulseDots(color: palette.tint(.ai))
        case .timer: TimerLabel(timer: services.timer, color: palette.tint(.timer))
        case .music: MusicBars(player: services.nowPlaying, color: palette.tint(.nowPlaying))
        }
    }
}

private struct ChargeLabel: View {
    @ObservedObject var system: SystemService
    var body: some View {
        Text("\(system.batteryLevel ?? 100)%")
            .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.green)
    }
}

private struct TimerLabel: View {
    @ObservedObject var timer: TimerService
    var color: Color
    var body: some View {
        Text(timer.label)
            .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(color)
            .contentTransition(.numericText(countsDown: true))
            .animation(.snappy, value: timer.label)
    }
}

private struct TimerRing: View {
    @ObservedObject var timer: TimerService
    var color: Color
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: 1 - timer.progress)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: timer.progress)
        }
        .frame(width: 15, height: 15)
    }
}

private struct MusicBars: View {
    @ObservedObject var player: NowPlayingService
    var color: Color
    var body: some View { Waveform(playing: player.isPlaying, color: color) }
}

// MARK: - Notification

private struct NoticeView: View {
    let notice: Notice
    let model: IslandModel
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notch.height)   // keep clear of the camera
            HStack(spacing: 12) {
                Image(systemName: notice.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(notice.kind.map { AnyShapeStyle(palette.gradient($0)) } ?? AnyShapeStyle(notice.tint.gradient), in: Circle())
                    .shadow(color: (notice.kind.map(palette.tint) ?? notice.tint).opacity(0.6), radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(notice.body)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(notice.opens == nil ? "now" : "open ›")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 34)
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: - Drop targets (files dragged toward the notch)

private struct DropTargets: View {
    @ObservedObject var model: IslandModel
    let services: Services

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notch.height)
            HStack(spacing: 12) {
                zone(.shelf, title: "Shelf", symbol: "tray.and.arrow.down.fill", tint: .cyan)
                zone(.airdrop, title: "AirDrop", symbol: "dot.radiowaves.left.and.right", tint: .blue)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 12)
        }
    }

    private func zone(_ z: IslandModel.DropZone, title: String, symbol: String, tint: Color) -> some View {
        let active = model.dropTarget == z
        return VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(active ? tint : .white.opacity(0.7))
                .symbolEffect(.bounce, value: active)
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(active ? 1 : 0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(active ? tint.opacity(0.18) : .white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(active ? tint : .white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        )
        .scaleEffect(active ? 1.03 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: active)
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { model.dropTarget == z },
            set: { on in
                if on { model.dropTarget = z } else if model.dropTarget == z { model.dropTarget = nil }
            }
        )) { providers in
            loadFileURLs(providers) { urls in
                if z == .shelf { services.shelf.add(urls) } else { ShelfService.airDrop(urls) }
                model.onDropFinished?(z, urls.count)
            }
            return true
        }
    }
}
