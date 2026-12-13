import AppKit
import AVFoundation
import Combine
import SwiftUI
import UniformTypeIdentifiers

final class PlayerWindow: NSWindow {
    weak var model: PlayerModel?

    override func sendEvent(_ event: NSEvent) {
        if let m = model, MainActor.assumeIsolated({ m.handle(event) }) { return }
        super.sendEvent(event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = PlayerModel()
    var window: PlayerWindow!
    private var cancellables = Set<AnyCancellable>()
    private var pending: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let video = VideoView(frame: .zero)
        let host = NSHostingView(rootView: RootView(m: model))
        host.sizingOptions = []
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear

        let container = NSView()
        container.wantsLayer = true
        for v in [video, host] {
            v.frame = container.bounds
            v.autoresizingMask = [.width, .height]
            container.addSubview(v)
        }
        video.playerLayer.player = model.player
        model.videoView = video

        let w = PlayerWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        w.model = model
        w.contentView = container
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = false
        w.backgroundColor = .black
        w.appearance = NSAppearance(named: .darkAqua)
        w.minSize = NSSize(width: 520, height: 320)
        w.acceptsMouseMovedEvents = true
        w.collectionBehavior.insert(.fullScreenPrimary)
        w.delegate = self
        w.setFrameAutosaveName("VideoPlayerMain")
        if !w.setFrameUsingName("VideoPlayerMain") { w.center() }
        w.makeKeyAndOrderFront(nil)
        window = w
        model.window = w
        NSApp.activate(ignoringOtherApps: true)

        // Traffic lights follow the controls
        model.$controlsVisible.removeDuplicates().sink { [weak w] visible in
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                w?.standardWindowButton(b)?.animator().alphaValue = visible ? 1 : 0
            }
        }.store(in: &cancellables)

        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        let start = pending + args
        if !start.isEmpty { model.open(start) }
        pending = []
    }

    // MARK: Delegate

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }

    func application(_ application: NSApplication, open urls: [URL]) {
        if window == nil { pending += urls } else { model.open(urls) }
    }

    func windowDidEnterFullScreen(_ notification: Notification) { model.isFullScreen = true; model.poke() }
    func windowDidExitFullScreen(_ notification: Notification) { model.isFullScreen = false; model.poke() }
    func windowDidResignKey(_ notification: Notification) { model.cancelHold() }

    // MARK: Actions

    @objc func openDocument(_ sender: Any?) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        var types: [UTType] = [.movie, .audiovisualContent, .audio]
        types += mediaExts.compactMap { UTType(filenameExtension: $0) }
        p.allowedContentTypes = types
        if p.runModal() == .OK { model.open(p.urls) }
    }

    @objc func addToPlaylist(_ sender: Any?) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        if p.runModal() == .OK { model.open(p.urls, append: true) }
    }

    @objc func loadSubtitles(_ sender: Any?) { model.pickSubtitleFile() }
    @objc func toggleOnTop(_ sender: Any?) { model.toggleAlwaysOnTop() }

    @objc func showShortcuts(_ sender: Any?) {
        let a = NSAlert()
        a.messageText = "Keyboard shortcuts"
        a.informativeText = """
        Space — play / pause  (hold = 2× speed)
        ← →  — seek 5s   ·   ⌥ ← →  10s   ·   ⇧ ← →  1s   ·   ⌃ ← →  60s
        ↑ ↓  — volume   ·   M mute
        F — full screen   ·   Esc exit
        [ ]  — slower / faster   ·   \\ normal speed
        , .  — previous / next frame
        L — loop A→B (press 3 times: start, end, off)
        S — screenshot (saved to Pictures + clipboard)
        C — cycle subtitles   ·   G / H subtitle delay
        N / B — next / previous in playlist
        P — playlist   ·   I picture-in-picture   ·   T always on top
        0–9 — jump to 0%–90%
        Double-click — full screen
        """
        a.runModal()
    }

    private func buildMenu() {
        let main = NSMenu()
        func add(_ menu: NSMenu, _ title: String, _ sel: Selector?, _ key: String = "",
                 _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = target
            menu.addItem(i)
        }
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(); main.addItem(item)
            let m = NSMenu(title: title); item.submenu = m
            return m
        }

        let app = submenu("Video Player")
        add(app, "About Video Player", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        app.addItem(.separator())
        add(app, "Hide Video Player", #selector(NSApplication.hide(_:)), "h")
        add(app, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        app.addItem(.separator())
        add(app, "Quit Video Player", #selector(NSApplication.terminate(_:)), "q")

        let file = submenu("File")
        add(file, "Open…", #selector(openDocument(_:)), "o", target: self)
        add(file, "Add to Playlist…", #selector(addToPlaylist(_:)), "o", [.command, .shift], target: self)
        let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recent = NSMenu(title: "Open Recent")
        recentItem.submenu = recent
        recent.perform(NSSelectorFromString("_setMenuName:"), with: "NSRecentDocumentsMenu")
        recent.addItem(withTitle: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        file.addItem(recentItem)
        file.addItem(.separator())
        add(file, "Load Subtitles…", #selector(loadSubtitles(_:)), "s", [.command, .option], target: self)
        file.addItem(.separator())
        add(file, "Close Window", #selector(NSWindow.performClose(_:)), "w")

        let view = submenu("View")
        add(view, "Always on Top", #selector(toggleOnTop(_:)), "", target: self)
        add(view, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])

        let win = submenu("Window")
        add(win, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        add(win, "Zoom", #selector(NSWindow.performZoom(_:)))
        NSApp.windowsMenu = win

        let help = submenu("Help")
        add(help, "Keyboard Shortcuts", #selector(showShortcuts(_:)), "/", [.command], target: self)
        NSApp.helpMenu = help

        NSApp.mainMenu = main
    }
}
