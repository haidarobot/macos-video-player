import AVFoundation
import AVKit
import AppKit
import Combine
import MediaPlayer
import UniformTypeIdentifiers

let mediaExts: Set<String> = [
    "mp4", "m4v", "mov", "mkv", "avi", "webm", "flv", "wmv", "ts", "m2ts", "mts", "mpg", "mpeg",
    "3gp", "rmvb", "divx", "mp3", "m4a", "flac", "wav", "aac", "aiff", "ogg", "opus",
]
/// Containers/codecs AVFoundation can't open — these are remuxed with ffmpeg first.
let convertExts: Set<String> = [
    "mkv", "avi", "webm", "flv", "wmv", "ts", "m2ts", "mts", "rmvb", "divx", "ogg", "opus",
]
let speedSteps: [Float] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 4]

struct HUDItem: Equatable {
    let id = UUID()
    var symbol: String
    var text: String
}

/// Time lives in its own object so only the seek bar / subtitles redraw on every tick.
@MainActor
final class Clock: ObservableObject {
    @Published var time: Double = 0
    @Published var duration: Double = 0
}

@MainActor
final class ThumbProvider: ObservableObject {
    @Published var image: NSImage?
    private var gen: AVAssetImageGenerator?
    private var task: Task<Void, Never>?
    private var cache: [Int: NSImage] = [:]

    func configure(asset: AVAsset?) {
        pending = nil
        cache = [:]
        image = nil
        guard let asset else { gen = nil; return }
        let g = AVAssetImageGenerator(asset: asset)
        g.maximumSize = CGSize(width: 320, height: 180)
        g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .positiveInfinity
        g.requestedTimeToleranceAfter = .positiveInfinity
        gen = g
    }

    private var pending: Double?
    private var running = false

    /// Latest-wins: while one frame is being decoded, only the newest requested time is kept,
    /// so the preview keeps updating while the mouse is still moving.
    func request(_ t: Double) {
        let key = Int(t / 2)
        if let c = cache[key] { image = c; pending = nil; return }
        pending = t
        guard !running else { return }
        running = true
        task = Task { [weak self] in
            while let self, let next = self.pending, !Task.isCancelled {
                self.pending = nil
                let k = Int(next / 2)
                if let c = self.cache[k] { self.image = c; continue }
                guard let gen = self.gen else { break }
                if let r = try? await gen.image(at: CMTime(seconds: next, preferredTimescale: 600)) {
                    let img = NSImage(cgImage: r.image, size: .zero)
                    if self.cache.count > 90 { self.cache.removeAll() }
                    self.cache[k] = img
                    self.image = img
                }
            }
            self?.running = false
        }
    }

    func cancel() { pending = nil }
}

@MainActor
final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    let clock = Clock()
    let thumbs = ThumbProvider()
    weak var window: NSWindow?
    weak var videoView: VideoView?
    private var pip: AVPictureInPictureController?

    @Published var title = ""
    @Published var isPlaying = false
    @Published var hasMedia = false
    @Published var status: String?
    @Published var controlsVisible = true
    @Published var hud: HUDItem?
    @Published var fastBadge = false
    @Published var speed: Float = 1
    @Published var volume: Float = 1
    @Published var muted = false
    @Published var loopA: Double?
    @Published var loopB: Double?
    @Published var playlist: [URL] = []
    @Published var index = -1
    @Published var showPlaylist = false
    @Published var audioOptions: [AVMediaSelectionOption] = []
    @Published var subOptions: [AVMediaSelectionOption] = []
    @Published var audioSel = 0
    @Published var subSel = -1          // -1 off, -2 external file, >= 0 embedded
    @Published var cues: [SubCue] = []
    @Published var subDelay: Double = 0
    @Published var alwaysOnTop = false
    @Published var isFullScreen = false

    var overControls = false

    private var externalCues: [SubCue] = []
    private var audioGroup: AVMediaSelectionGroup?
    private var subGroup: AVMediaSelectionGroup?
    private var timeObs: Any?
    private var cancellables = Set<AnyCancellable>()
    private var itemStatusObs: AnyCancellable?
    private var loadTask: Task<Void, Never>?
    private var hudTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var holdTask: Task<Void, Never>?
    private var deadline = Date()
    private var scrubbing = false
    private var spaceIsDown = false
    private var holdFast = false
    private var wasPlayingBeforeHold = false
    private var seekBase: (target: Double, at: Date)?
    private var tempFiles: [URL] = []
    private var ffProc: Process?
    private var currentOriginal: URL?

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: "volume") != nil { volume = d.float(forKey: "volume") }
        player.volume = volume
        player.preventsDisplaySleepDuringVideoPlayback = true
        player.automaticallyWaitsToMinimizeStalling = true

        timeObs = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in self?.isPlaying = (s != .paused) }
            .store(in: &cancellables)

        $isPlaying.removeDuplicates().dropFirst().sink { [weak self] playing in
            guard let self else { return }
            if playing { self.poke() } else { self.controlsVisible = true; self.saveResume() }
            self.updateNowPlaying()
        }.store(in: &cancellables)

        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.itemEnded() }
            .store(in: &cancellables)

        setupRemoteCommands()
    }

    // MARK: - Opening

    func open(_ urls: [URL], append: Bool = false) {
        var items: [URL] = []
        for u in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let kids = (try? FileManager.default.contentsOfDirectory(
                    at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                items += kids.filter { mediaExts.contains($0.pathExtension.lowercased()) }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } else if mediaExts.contains(u.pathExtension.lowercased()) {
                items.append(u)
            }
        }
        guard !items.isEmpty else { return }
        if append && hasMedia {
            playlist += items
        } else {
            playlist = items
            load(index: 0)
        }
    }

    func load(index i: Int) {
        guard playlist.indices.contains(i) else { return }
        saveResume()
        index = i
        loadTask?.cancel()
        ffProc?.terminate()
        loadTask = Task { await prepare(playlist[i]) }
    }

    func next() { if index + 1 < playlist.count { load(index: index + 1) } }
    func previous() {
        if clock.time > 3 { seek(to: 0) }
        else if index > 0 { load(index: index - 1) }
        else { seek(to: 0) }
    }

    private func prepare(_ url: URL, forceConvert: Bool = false) async {
        currentOriginal = url
        title = url.deletingPathExtension().lastPathComponent
        status = nil
        var playURL = url
        var converted = false
        var needs = forceConvert || convertExts.contains(url.pathExtension.lowercased())
        if !needs {
            let ok = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
            needs = !ok
        }
        if Task.isCancelled { return }
        if needs {
            guard let out = await convert(url) else { return }
            if Task.isCancelled { try? FileManager.default.removeItem(at: out); return }
            playURL = out
            converted = true
        }
        status = nil
        await startItem(playURL, original: url, converted: converted)
    }

    private func startItem(_ playURL: URL, original: URL, converted: Bool) async {
        cleanupTemp(except: converted ? playURL : nil)
        if converted { tempFiles.append(playURL) }
        NSDocumentController.shared.noteNewRecentDocumentURL(original)

        let asset = AVURLAsset(url: playURL)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        let dur = (try? await asset.load(.duration).seconds) ?? 0
        if Task.isCancelled { return }

        itemStatusObs = item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] s in
            guard let self, s == .failed else { return }
            if !converted {
                self.loadTask = Task { await self.prepare(original, forceConvert: true) }
            } else {
                self.status = "This file can't be played"
            }
        }

        // reset per-file state
        loopA = nil; loopB = nil; removeABObserver()
        externalCues = []; cues = []; subSel = -1; subDelay = 0
        audioOptions = []; subOptions = []; audioGroup = nil; subGroup = nil
        clock.duration = dur.isFinite ? dur : 0
        clock.time = 0
        thumbs.configure(asset: asset)

        player.replaceCurrentItem(with: item)
        player.defaultRate = speed
        hasMedia = true

        if let saved = (UserDefaults.standard.dictionary(forKey: "resume")?[original.path] as? Double),
           saved > 5, dur > 0, saved < dur - 10 {
            await item.seek(to: CMTime(seconds: saved, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            flash("arrow.counterclockwise", "Resumed \(fmt(saved))")
            clock.time = saved
        }
        player.play()
        poke()
        Task { await self.afterLoad(asset, original: original) }
    }

    private func afterLoad(_ asset: AVURLAsset, original: URL) async {
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (size, tf) = try? await track.load(.naturalSize, .preferredTransform) {
            let r = CGRect(origin: .zero, size: size).applying(tf)
            fitWindow(to: CGSize(width: abs(r.width), height: abs(r.height)))
        }
        if let g = try? await asset.loadMediaSelectionGroup(for: .audible) {
            audioGroup = g
            audioOptions = g.options
            if let cur = player.currentItem?.currentMediaSelection.selectedMediaOption(in: g),
               let i = g.options.firstIndex(of: cur) { audioSel = i }
        }
        if let g = try? await asset.loadMediaSelectionGroup(for: .legible) {
            subGroup = g
            subOptions = g.options
        }
        // sidecar subtitles with the same name
        let base = original.deletingPathExtension()
        for ext in ["srt", "vtt"] {
            let u = base.appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: u.path) { loadSubtitleFile(u); break }
        }
        updateNowPlaying()
    }

    private func itemEnded() {
        if let o = currentOriginal {
            var d = UserDefaults.standard.dictionary(forKey: "resume") ?? [:]
            d.removeValue(forKey: o.path)
            UserDefaults.standard.set(d, forKey: "resume")
        }
        if index + 1 < playlist.count { next() } else { controlsVisible = true }
    }

    // MARK: - ffmpeg fallback (mkv, avi, webm …)

    private func which(_ name: String) -> String? {
        ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
            .map { "\($0)/\(name)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private struct Probe { var video: String?; var audio: [String] = []; var subs: [String] = []; var duration = 0.0 }

    private func probe(_ exe: String, _ url: URL) async -> Probe {
        let data: Data? = await Task.detached(priority: .utility) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = ["-v", "error", "-show_entries", "stream=codec_type,codec_name:format=duration", "-of", "json", url.path]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let d = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return d
        }.value
        var out = Probe()
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return out }
        for s in (obj["streams"] as? [[String: Any]]) ?? [] {
            let type = s["codec_type"] as? String
            let codec = (s["codec_name"] as? String) ?? ""
            switch type {
            case "video": if out.video == nil { out.video = codec }
            case "audio": out.audio.append(codec)
            case "subtitle": out.subs.append(codec)
            default: break
            }
        }
        if let f = obj["format"] as? [String: Any], let d = f["duration"] as? String { out.duration = Double(d) ?? 0 }
        return out
    }

    private func convert(_ url: URL) async -> URL? {
        guard let ffmpeg = which("ffmpeg"), let ffprobe = which("ffprobe") else {
            status = "Needs ffmpeg — run: brew install ffmpeg"
            return nil
        }
        status = "Preparing…"
        let info = await probe(ffprobe, url)
        if Task.isCancelled { return nil }

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("VideoPlayerTmp", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        let audioOnly = info.video == nil
        let out = tmpDir.appendingPathComponent(UUID().uuidString).appendingPathExtension(audioOnly ? "m4a" : "mp4")

        let textSubs: Set<String> = ["subrip", "ass", "ssa", "mov_text", "webvtt", "text"]
        let canKeepSubs = !info.subs.isEmpty && info.subs.allSatisfy { textSubs.contains($0) }

        func build(subs: Bool) -> [String] {
            var args = ["-nostdin", "-y", "-v", "error", "-progress", "pipe:1", "-nostats", "-i", url.path]
            if audioOnly {
                args += ["-vn", "-c:a", "aac", "-b:a", "192k"]
            } else {
                args += ["-map", "0:v:0", "-map", "0:a?"]
                if ["h264", "hevc", "mpeg4"].contains(info.video ?? "") {
                    args += ["-c:v", "copy"]
                    if info.video == "hevc" { args += ["-tag:v", "hvc1"] }
                } else {
                    args += ["-c:v", "h264_videotoolbox", "-b:v", "10M", "-pix_fmt", "yuv420p"]
                }
                let copyA = !info.audio.isEmpty && info.audio.allSatisfy { ["aac", "ac3", "eac3", "mp3", "alac"].contains($0) }
                args += copyA ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k", "-ac", "2"]
                args += subs ? ["-map", "0:s?", "-c:s", "mov_text"] : ["-sn"]
                args += ["-movflags", "+faststart"]
            }
            args.append(out.path)
            return args
        }

        var ok = await runFFmpeg(ffmpeg, build(subs: canKeepSubs), duration: info.duration)
        if !ok && !Task.isCancelled && canKeepSubs {
            ok = await runFFmpeg(ffmpeg, build(subs: false), duration: info.duration)
        }
        if Task.isCancelled { try? FileManager.default.removeItem(at: out); return nil }
        guard ok else {
            try? FileManager.default.removeItem(at: out)
            status = "Couldn't convert this file"
            return nil
        }
        return out
    }

    private func runFFmpeg(_ exe: String, _ args: [String], duration: Double) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.qualityOfService = .utility
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            out.fileHandleForReading.readabilityHandler = { [weak self] h in
                let d = h.availableData
                guard !d.isEmpty, let s = String(data: d, encoding: .utf8), duration > 0 else { return }
                for line in s.split(separator: "\n") where line.hasPrefix("out_time_us=") {
                    if let us = Double(line.dropFirst(12)) {
                        let pct = Int(min(99, max(0, us / 1e6 / duration * 100)))
                        Task { @MainActor in self?.status = "Preparing… \(pct)%" }
                    }
                }
            }
            p.terminationHandler = { proc in
                out.fileHandleForReading.readabilityHandler = nil
                cont.resume(returning: proc.terminationStatus == 0)
            }
            do {
                try p.run()
                ffProc = p
            } catch {
                cont.resume(returning: false)
            }
        }
    }

    private func cleanupTemp(except keep: URL? = nil) {
        for u in tempFiles where u != keep { try? FileManager.default.removeItem(at: u) }
        tempFiles = tempFiles.filter { $0 == keep }
    }

    func shutdown() {
        saveResume()
        ffProc?.terminate()
        cleanupTemp()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("VideoPlayerTmp")
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - Transport

    private func tick(_ t: Double) {
        guard !scrubbing else { return }
        if let a = loopA, let b = loopB, t >= b, t < b + 1.5 {
            seek(to: a, silent: true)
            return
        }
        if controlsVisible || !cues.isEmpty { clock.time = t }
    }

    var currentTime: Double {
        if let b = seekBase, Date().timeIntervalSince(b.at) < 0.4 { return b.target }
        let t = player.currentTime().seconds
        return t.isFinite ? t : 0
    }

    func togglePlay() {
        guard hasMedia else { return }
        if player.timeControlStatus == .paused {
            if clock.duration > 0, currentTime >= clock.duration - 0.3 { seek(to: 0, silent: true) }
            player.play()
            flash("play.fill")
        } else {
            player.pause()
            flash("pause.fill")
        }
    }

    func seek(by d: Double) {
        guard hasMedia else { return }
        seek(to: currentTime + d, silent: true)
        let sym: String
        switch abs(d) {
        case 5, 10, 15, 30, 45, 60: sym = d > 0 ? "goforward.\(Int(abs(d)))" : "gobackward.\(Int(abs(d)))"
        default: sym = d > 0 ? "goforward" : "gobackward"
        }
        flash(sym, abs(d) == 5 || abs(d) == 10 ? "" : "\(d > 0 ? "+" : "−")\(Int(abs(d)))s")
        poke()
    }

    func seek(to t: Double, silent: Bool = false) {
        let upper = clock.duration > 0 ? max(0, clock.duration - 0.05) : t
        let c = min(max(0, t), upper)
        seekBase = (c, Date())
        clock.time = c
        player.seek(to: CMTime(seconds: c, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func scrub(to t: Double) {
        scrubbing = true
        clock.time = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600),
                    toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity)
    }

    func endScrub(at t: Double) {
        scrubbing = false
        seek(to: t)
    }

    func stepFrame(_ forward: Bool) {
        guard hasMedia else { return }
        player.pause()
        player.currentItem?.step(byCount: forward ? 1 : -1)
        flash(forward ? "forward.frame.fill" : "backward.frame.fill")
    }

    // Hold-to-fast-forward (like YouTube / VLC)
    func spaceDown() {
        guard !spaceIsDown else { return }
        spaceIsDown = true
        holdFast = false
        holdTask?.cancel()
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard let self, !Task.isCancelled, self.spaceIsDown, self.hasMedia else { return }
            self.beginFast()
        }
    }

    func spaceUp() {
        guard spaceIsDown else { return }
        spaceIsDown = false
        holdTask?.cancel()
        if holdFast { endFast() } else { togglePlay() }
    }

    private func beginFast() {
        holdFast = true
        wasPlayingBeforeHold = player.timeControlStatus != .paused
        player.rate = 2
        fastBadge = true
    }

    private func endFast() {
        holdFast = false
        fastBadge = false
        if wasPlayingBeforeHold { player.rate = speed } else { player.pause() }
    }

    func cancelHold() {
        if spaceIsDown { spaceIsDown = false; holdTask?.cancel(); if holdFast { endFast() } }
    }

    func setSpeed(_ s: Float) {
        speed = s
        player.defaultRate = s
        if isPlaying && !holdFast { player.rate = s }
        flash("speedometer", fmtSpeed(s))
    }

    func stepSpeed(_ up: Bool) {
        let i = speedSteps.enumerated().min { abs($0.element - speed) < abs($1.element - speed) }?.offset ?? 3
        let n = min(max(i + (up ? 1 : -1), 0), speedSteps.count - 1)
        setSpeed(speedSteps[n])
    }

    func changeVolume(_ delta: Float) {
        volume = min(max(volume + delta, 0), 1)
        player.volume = volume
        if volume > 0 { muted = false; player.isMuted = false }
        UserDefaults.standard.set(volume, forKey: "volume")
        flash(volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", "\(Int(volume * 100))%")
    }

    func setVolume(_ v: Float) {
        volume = min(max(v, 0), 1)
        player.volume = volume
        muted = false; player.isMuted = false
        UserDefaults.standard.set(volume, forKey: "volume")
    }

    func toggleMute() {
        muted.toggle()
        player.isMuted = muted
        flash(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", muted ? "Muted" : "\(Int(volume * 100))%")
    }

    func cycleLoop() {
        guard hasMedia else { return }
        if loopA == nil {
            loopA = currentTime
            flash("a.circle.fill", "Loop start")
        } else if loopB == nil {
            let t = currentTime
            guard t > (loopA ?? 0) + 0.5 else { return }
            loopB = t
            installABObserver()
            flash("repeat", "Looping A–B")
        } else {
            loopA = nil; loopB = nil
            removeABObserver()
            flash("repeat", "Loop off")
        }
    }

    private func installABObserver() {}
    private func removeABObserver() {}

    // MARK: - Tracks & subtitles

    func selectAudio(_ i: Int) {
        guard let g = audioGroup, audioOptions.indices.contains(i) else { return }
        player.currentItem?.select(audioOptions[i], in: g)
        audioSel = i
        flash("waveform", audioOptions[i].displayName)
    }

    func selectSubtitle(_ i: Int) {
        subSel = i
        if let g = subGroup { player.currentItem?.select(nil, in: g) }
        cues = []
        if i == -2 {
            cues = externalCues
        } else if i >= 0, let g = subGroup, subOptions.indices.contains(i) {
            player.currentItem?.select(subOptions[i], in: g)
        }
        flash("captions.bubble.fill", i == -1 ? "Off" : (i == -2 ? "External" : subOptions[i].displayName))
    }

    func cycleSubtitles() {
        var choices: [Int] = [-1]
        if !externalCues.isEmpty { choices.append(-2) }
        choices += Array(subOptions.indices)
        let cur = choices.firstIndex(of: subSel) ?? 0
        selectSubtitle(choices[(cur + 1) % choices.count])
    }

    func loadSubtitleFile(_ url: URL) {
        let parsed = SubtitleParser.load(url)
        guard !parsed.isEmpty else { flash("exclamationmark.triangle", "No subtitles found"); return }
        externalCues = parsed
        selectSubtitle(-2)
    }

    func pickSubtitleFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) }
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url { loadSubtitleFile(u) }
    }

    func adjustSubDelay(_ d: Double) {
        subDelay += d
        flash("captions.bubble", String(format: "%+.1fs", subDelay))
    }

    // MARK: - Window features

    func toggleFullScreen() { window?.toggleFullScreen(nil) }

    func toggleAlwaysOnTop() {
        alwaysOnTop.toggle()
        window?.level = alwaysOnTop ? .floating : .normal
        flash(alwaysOnTop ? "pin.fill" : "pin.slash", alwaysOnTop ? "Always on top" : "Normal")
    }

    func togglePiP() {
        guard hasMedia, AVPictureInPictureController.isPictureInPictureSupported(),
              let layer = videoView?.playerLayer else { return }
        if pip == nil { pip = AVPictureInPictureController(playerLayer: layer) }
        guard let pip else { return }
        if pip.isPictureInPictureActive { pip.stopPictureInPicture() } else { pip.startPictureInPicture() }
    }

    func screenshot() {
        guard let item = player.currentItem else { return }
        let gen = AVAssetImageGenerator(asset: item.asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        let t = player.currentTime()
        let name = title
        Task {
            guard let r = try? await gen.image(at: t) else { return }
            let rep = NSBitmapImageRep(cgImage: r.image)
            guard let png = rep.representation(using: .png, properties: [:]) else { return }
            let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            let f = dir.appendingPathComponent("\(name) \(fmt(t.seconds).replacingOccurrences(of: ":", with: "-")).png")
            try? png.write(to: f)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(png, forType: .png)
            flash("camera.fill", "Saved to Pictures")
        }
    }

    private func fitWindow(to size: CGSize) {
        guard let w = window, !isFullScreen, size.width > 0, size.height > 0,
              let screen = w.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        var cw = min(size.width, vis.width * 0.8)
        var ch = cw * size.height / size.width
        if ch > vis.height * 0.8 { ch = vis.height * 0.8; cw = ch * size.width / size.height }
        if cw < 640 { cw = 640; ch = cw * size.height / size.width }
        var f = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: cw, height: ch))
        let c = CGPoint(x: w.frame.midX, y: w.frame.midY)
        f.origin = CGPoint(x: c.x - f.width / 2, y: c.y - f.height / 2)
        f.origin.x = min(max(f.origin.x, vis.minX), vis.maxX - f.width)
        f.origin.y = min(max(f.origin.y, vis.minY), vis.maxY - f.height)
        w.setFrame(f, display: true, animate: true)
    }

    // MARK: - HUD / controls visibility

    func flash(_ symbol: String, _ text: String = "") {
        hud = HUDItem(symbol: symbol, text: text)
        hudTask?.cancel()
        hudTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { self?.hud = nil }
        }
    }

    func poke() {
        deadline = Date().addingTimeInterval(2.5)
        if !controlsVisible {
            controlsVisible = true
            clock.time = currentTime
        }
        if hideTask == nil { hideTask = Task { [weak self] in await self?.hideLoop() } }
    }

    private func hideLoop() async {
        while !Task.isCancelled {
            let d = deadline.timeIntervalSinceNow
            if d > 0 { try? await Task.sleep(for: .seconds(d)); continue }
            if !isPlaying || !hasMedia { break }
            if overControls { deadline = Date().addingTimeInterval(1); continue }
            controlsVisible = false
            NSCursor.setHiddenUntilMouseMoves(true)
            break
        }
        hideTask = nil
    }

    // MARK: - Resume

    func saveResume() {
        guard hasMedia, let o = currentOriginal, clock.duration > 60 else { return }
        let t = player.currentTime().seconds
        guard t.isFinite else { return }
        var d = UserDefaults.standard.dictionary(forKey: "resume") ?? [:]
        if t > 5 && t < clock.duration - 10 { d[o.path] = t } else { d.removeValue(forKey: o.path) }
        if d.count > 200 { d = [:] }
        UserDefaults.standard.set(d, forKey: "resume")
    }

    // MARK: - Now Playing / media keys

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.play() }; return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.pause() }; return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlay() }; return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }; return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }; return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }; return .success
        }
    }

    private func updateNowPlaying() {
        guard hasMedia else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: clock.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime().seconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(speed) : 0.0,
        ]
    }

    // MARK: - Keyboard / mouse (called from the window before normal dispatch)

    func handle(_ e: NSEvent) -> Bool {
        switch e.type {
        case .mouseMoved:
            poke()
            return false

        case .leftMouseDown:
            poke()
            guard hasMedia, !overControls, let cv = window?.contentView else { return false }
            if e.locationInWindow.y > cv.bounds.height - 32 { return false }
            if e.clickCount == 1 { togglePlay() }
            else if e.clickCount == 2 { togglePlay(); toggleFullScreen() }
            return false

        case .keyUp:
            if e.keyCode == 49 { spaceUp(); return true }
            return false

        case .keyDown:
            let f = e.modifierFlags
            if f.contains(.command) { return false }
            let step: Double = f.contains(.option) ? 10 : f.contains(.control) ? 60 : f.contains(.shift) ? 1 : 5
            switch e.keyCode {
            case 49: if !e.isARepeat { spaceDown() }; return true
            case 123: seek(by: -step); return true
            case 124: seek(by: step); return true
            case 126: changeVolume(0.05); poke(); return true
            case 125: changeVolume(-0.05); poke(); return true
            case 53:
                if isFullScreen { toggleFullScreen(); return true }
                return false
            default: break
            }
            guard let ch = e.charactersIgnoringModifiers?.lowercased(), ch.count == 1 else { return false }
            if e.isARepeat && ch != "g" && ch != "h" && ch != "," && ch != "." { return true }
            switch ch {
            case "f": toggleFullScreen()
            case "m": toggleMute()
            case "s": screenshot()
            case "]": stepSpeed(true)
            case "[": stepSpeed(false)
            case "\\": setSpeed(1)
            case ",": stepFrame(false)
            case ".": stepFrame(true)
            case "l": cycleLoop()
            case "p": showPlaylist.toggle(); poke()
            case "n": next()
            case "b": previous()
            case "c": cycleSubtitles()
            case "g": adjustSubDelay(-0.1)
            case "h": adjustSubDelay(0.1)
            case "t": toggleAlwaysOnTop()
            case "i": togglePiP()
            default:
                if let d = Int(ch), hasMedia, clock.duration > 0 {
                    seek(to: clock.duration * Double(d) / 10)
                    flash("percent", "\(d * 10)%")
                } else { return false }
            }
            return true

        default:
            return false
        }
    }
}

func fmt(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s)
    let h = t / 3600, m = t % 3600 / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

func fmtSpeed(_ s: Float) -> String {
    let v = s == s.rounded() ? String(Int(s)) : String(format: "%g", s)
    return "\(v)×"
}
