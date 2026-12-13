import AVFoundation
import SwiftUI

// MARK: - Small building blocks

struct IconButton: View {
    let symbol: String
    var size: CGFloat = 16
    var active = false
    let action: () -> Void
    @LocalState private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white.opacity(hover ? 0.18 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hover = $0 }
    }
}

struct MenuLabel: View {
    let symbol: String
    var active = false
    @LocalState private var hover = false
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(active ? Color.accentColor : Color.white)
            .frame(width: 34, height: 34)
            .background(Circle().fill(.white.opacity(hover ? 0.18 : 0)))
            .onHover { hover = $0 }
    }
}

struct MiniSlider: View {
    @Binding var value: Double
    @LocalState private var hover = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: max(0, g.size.width * value))
            }
            .frame(height: hover ? 6 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                value = min(max(v.location.x / g.size.width, 0), 1)
            })
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
        }
        .frame(width: 84, height: 20)
    }
}

// MARK: - Seek bar

struct SeekBar: View {
    @ObservedObject var m: PlayerModel
    @ObservedObject var clock: Clock
    @ObservedObject var thumbs: ThumbProvider
    @LocalState private var hoverX: CGFloat?
    @LocalState private var dragging = false

    var body: some View {
        HStack(spacing: 12) {
            Text(fmt(clock.time))
                .frame(minWidth: 44, alignment: .trailing)
            GeometryReader { g in
                let w = max(g.size.width, 1)
                let dur = max(clock.duration, 0.001)
                let frac = min(max(clock.time / dur, 0), 1)
                let active = hoverX != nil || dragging
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22)).frame(height: active ? 8 : 5)
                    Capsule().fill(.white).frame(width: w * frac, height: active ? 8 : 5)
                    ForEach([m.loopA, m.loopB].compactMap { $0 }, id: \.self) { t in
                        Capsule().fill(Color.yellow)
                            .frame(width: 3, height: 14)
                            .offset(x: w * min(t / dur, 1) - 1.5)
                    }
                    if active {
                        Circle().fill(.white).frame(width: 14, height: 14)
                            .shadow(color: .black.opacity(0.3), radius: 2)
                            .offset(x: w * frac - 7)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.12), value: active)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        dragging = true
                        let t = min(max(v.location.x / w, 0), 1) * dur
                        hoverX = min(max(v.location.x, 0), w)
                        thumbs.request(t)
                        m.scrub(to: t)
                    }
                    .onEnded { v in
                        dragging = false
                        m.endScrub(at: min(max(v.location.x / w, 0), 1) * dur)
                    })
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        hoverX = p.x
                        thumbs.request(min(max(p.x / w, 0), 1) * dur)
                    case .ended:
                        hoverX = nil
                        thumbs.cancel()
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let x = hoverX {
                        let t = min(max(x / w, 0), 1) * dur
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10).fill(.black)
                                if let img = thumbs.image {
                                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                                }
                            }
                            .frame(width: 160, height: 90)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.25), lineWidth: 1))
                            Text(fmt(t))
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .glassEffect(.regular, in: .capsule)
                        }
                        .offset(x: min(max(x - 80, 0), w - 160), y: -142)
                        .allowsHitTesting(false)
                    }
                }
            }
            .frame(height: 22)
            Text("−" + fmt(max(clock.duration - clock.time, 0)))
                .frame(minWidth: 44, alignment: .leading)
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.9))
    }
}

// MARK: - Bottom panel

struct BottomPanel: View {
    @ObservedObject var m: PlayerModel

    var body: some View {
        VStack(spacing: 6) {
            SeekBar(m: m, clock: m.clock, thumbs: m.thumbs)
            ZStack {
                HStack(spacing: 4) {
                    IconButton(symbol: m.muted || m.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill") { m.toggleMute() }
                    MiniSlider(value: Binding(
                        get: { m.muted ? 0 : Double(m.volume) },
                        set: { m.setVolume(Float($0)) }))
                    Spacer()
                }
                HStack(spacing: 6) {
                    IconButton(symbol: "backward.end.fill") { m.previous() }
                    IconButton(symbol: "gobackward.10", size: 19) { m.seek(by: -10) }
                    IconButton(symbol: m.isPlaying ? "pause.fill" : "play.fill", size: 24) { m.togglePlay() }
                    IconButton(symbol: "goforward.10", size: 19) { m.seek(by: 10) }
                    IconButton(symbol: "forward.end.fill") { m.next() }
                }
                HStack(spacing: 2) {
                    Spacer()
                    speedMenu
                    audioMenu
                    subtitleMenu
                    IconButton(symbol: "repeat", active: m.loopA != nil) { m.cycleLoop() }
                    IconButton(symbol: "camera") { m.screenshot() }
                    IconButton(symbol: "pip.enter") { m.togglePiP() }
                    IconButton(symbol: "list.bullet", active: m.showPlaylist) { m.showPlaylist.toggle() }
                    IconButton(symbol: m.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                        m.toggleFullScreen()
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 28)
        .padding(.bottom, 22)
        .onHover { m.overControls = $0 }
    }

    private var speedMenu: some View {
        Menu {
            ForEach(speedSteps, id: \.self) { s in
                Button { m.setSpeed(s) } label: {
                    if m.speed == s { Label(fmtSpeed(s), systemImage: "checkmark") } else { Text(fmtSpeed(s)) }
                }
            }
        } label: {
            Text(fmtSpeed(m.speed))
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(m.speed == 1 ? Color.white : Color.accentColor)
                .frame(minWidth: 40, minHeight: 34)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var audioMenu: some View {
        Menu {
            if m.audioOptions.isEmpty { Text("No audio tracks") }
            ForEach(Array(m.audioOptions.enumerated()), id: \.offset) { i, o in
                Button { m.selectAudio(i) } label: {
                    if m.audioSel == i { Label(o.displayName, systemImage: "checkmark") } else { Text(o.displayName) }
                }
            }
        } label: { MenuLabel(symbol: "waveform") }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var subtitleMenu: some View {
        Menu {
            Button { m.selectSubtitle(-1) } label: {
                if m.subSel == -1 { Label("Off", systemImage: "checkmark") } else { Text("Off") }
            }
            ForEach(Array(m.subOptions.enumerated()), id: \.offset) { i, o in
                Button { m.selectSubtitle(i) } label: {
                    if m.subSel == i { Label(o.displayName, systemImage: "checkmark") } else { Text(o.displayName) }
                }
            }
            if !m.cues.isEmpty || m.subSel == -2 {
                Button { m.selectSubtitle(-2) } label: { Label("External file", systemImage: "checkmark") }
            }
            Divider()
            Button("Load subtitle file…") { m.pickSubtitleFile() }
            Button("Delay −0.1s  (G)") { m.adjustSubDelay(-0.1) }
            Button("Delay +0.1s  (H)") { m.adjustSubDelay(0.1) }
        } label: { MenuLabel(symbol: "captions.bubble", active: m.subSel != -1) }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Playlist

struct PlaylistPanel: View {
    @ObservedObject var m: PlayerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Playlist").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(m.playlist.count)").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(m.playlist.enumerated()), id: \.offset) { i, u in
                        Button { m.load(index: i) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: i == m.index ? "play.fill" : "")
                                    .font(.system(size: 10))
                                    .frame(width: 14)
                                Text(u.deletingPathExtension().lastPathComponent)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 13, weight: i == m.index ? .semibold : .regular))
                            .foregroundStyle(i == m.index ? Color.accentColor : Color.white)
                            .padding(.horizontal, 8).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(i == m.index ? 0.12 : 0)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusable(false)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .onHover { m.overControls = $0 }
    }
}

// MARK: - Overlays

struct HUDView: View {
    let item: HUDItem
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol).font(.system(size: 26, weight: .medium))
            if !item.text.isEmpty {
                Text(item.text).font(.system(size: 20, weight: .semibold).monospacedDigit())
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.vertical, 15)
        .glassEffect(.regular, in: .capsule)
    }
}

struct SubtitleOverlay: View {
    @ObservedObject var m: PlayerModel
    @ObservedObject var clock: Clock

    var body: some View {
        GeometryReader { g in
            let text = SubtitleParser.cue(at: clock.time - m.subDelay, in: m.cues)?.text
            VStack {
                Spacer()
                if let text {
                    Text(text)
                        .font(.system(size: max(18, g.size.width / 40), weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 2)
                        .shadow(color: .black.opacity(0.8), radius: 6)
                        .padding(.horizontal, 60)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, m.controlsVisible ? 150 : 48)
            .animation(.easeOut(duration: 0.2), value: m.controlsVisible)
        }
        .allowsHitTesting(false)
    }
}

struct EmptyState: View {
    @ObservedObject var m: PlayerModel
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.white.opacity(0.9))
            Text("Drop a video here")
                .font(.system(size: 20, weight: .semibold))
            Text("or press ⌘O  ·  mkv, avi, webm and more are supported")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.65))
            Button("Open…") { NSApp.sendAction(#selector(AppDelegate.openDocument(_:)), to: nil, from: nil) }
                .buttonStyle(.glass)
                .controlSize(.large)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 44).padding(.vertical, 32)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .onHover { m.overControls = $0 }
    }
}

// MARK: - Root

struct RootView: View {
    @ObservedObject var m: PlayerModel

    var body: some View {
        ZStack {
            if !m.hasMedia && m.status == nil { EmptyState(m: m) }

            if !m.cues.isEmpty { SubtitleOverlay(m: m, clock: m.clock) }

            if m.hasMedia && m.controlsVisible {
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        Text(m.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 16).padding(.vertical, 7)
                            .glassEffect(.regular, in: .capsule)
                            .frame(maxWidth: 460)
                        Spacer()
                    }
                    .padding(.top, 8)
                    Spacer()
                    BottomPanel(m: m)
                }
                .transition(.opacity)

                if m.showPlaylist {
                    HStack {
                        Spacer()
                        PlaylistPanel(m: m)
                    }
                    .padding(.trailing, 28)
                    .padding(.top, 56)
                    .padding(.bottom, 150)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            if m.fastBadge {
                VStack {
                    HStack(spacing: 6) {
                        Image(systemName: "forward.fill")
                        Text("2×").monospacedDigit()
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 48)
                    Spacer()
                }
                .transition(.opacity)
            }

            if let h = m.hud {
                HUDView(item: h).id(h.id).transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            if let s = m.status {
                HStack(spacing: 12) {
                    if s.hasPrefix("Preparing") { ProgressView().controlSize(.small) }
                    Text(s).font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22).padding(.vertical, 13)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .animation(.easeOut(duration: 0.22), value: m.controlsVisible)
        .animation(.easeOut(duration: 0.18), value: m.hud)
        .animation(.easeOut(duration: 0.2), value: m.fastBadge)
        .animation(.easeOut(duration: 0.22), value: m.showPlaylist)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            var urls: [URL] = []
            let lock = NSLock()
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { lock.lock(); urls.append(url); lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                MainActor.assumeIsolated { m.open(sorted) }
            }
            return true
        }
    }
}

// `@State` is a macro in the newest SDK and needs Xcode's plugin; this tiny stand-in works with plain Command Line Tools.
final class LocalBox<T>: ObservableObject {
    @Published var value: T
    init(_ v: T) { value = v }
}

@propertyWrapper
struct LocalState<T>: DynamicProperty {
    @StateObject private var box: LocalBox<T>
    init(wrappedValue: T) { _box = StateObject(wrappedValue: LocalBox(wrappedValue)) }
    var wrappedValue: T {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
    var projectedValue: Binding<T> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }
}
