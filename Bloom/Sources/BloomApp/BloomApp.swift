import SwiftUI
import AppKit
import BloomCore

/// Vesper's entry point. The app runs on AppKit, so its one window is ours: full screen can then
/// cover the whole display (the strip beside the camera housing included) instead of leaving the
/// black band that macOS's own full screen keeps on Macs with a notch.
@main
enum VesperMain {
    static let delegate = AppDelegate()          // NSApplication holds its delegate weakly
    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = Controller()
    private var main: MainWindow?
    private lazy var keepAwake = KeepAwake(model: controller.model)

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        UserDefaults.standard.set(false, forKey: "NSFullScreenMenuItemEverywhere")   // ours is in View
        NSApp.mainMenu = Menus.build(target: self)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.model.playSplash()          // "Vesper" on glass, then the flower forms
        main = MainWindow(model: controller.model)
        controller.start()
        main?.show()
        if let w = main?.window { keepAwake.watch(w) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidChangeScreenParameters(_ notification: Notification) { main?.refit() }

    // MARK: Menu actions

    @objc func playPause() { controller.send(.playPause) }
    @objc func nextSong() { controller.send(.next) }
    @objc func previousSong() { controller.send(.previous) }
    @objc func shuffle() { controller.send(.shuffle) }
    @objc func cycleRepeat() { controller.send(.cycleRepeat) }
    @objc func zoomIn() { controller.model.scene.zoom(by: 1.6, at: SIMD2(0.31, 0.35), aspect: 1.63) }
    @objc func zoomOut() { controller.model.scene.zoom(by: 1 / 1.6, at: SIMD2(0.31, 0.35), aspect: 1.63) }
    @objc func normalView() { controller.model.scene.resetView() }
    @objc func rideDragon() { controller.rideNextDragon() }
    @objc func previewDrop() { controller.previewDrop() }
    @objc func previewEnding() { controller.previewEnding() }
    @objc func toggleWholeScreen() { main?.toggle() }
    @objc func screenSaverSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension")!)
    }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleWholeScreen) {
            item.title = main?.isWhole == true ? "Exit Full Screen" : "Enter Full Screen"
        }
        return true
    }
}

// MARK: - The window

/// A window that may sit over the whole screen, menu bar strip included, while in full screen.
final class VesperWindow: NSWindow {
    var whole = false
    var onToggle: (() -> Void)?
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        whole ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
    /// The green button, ⌃⌘F, Fn-F and the Window menu all come here: our full screen, not macOS's.
    override func toggleFullScreen(_ sender: Any?) { onToggle?() }
    /// macOS's own full screen, for when something enters it some other way (Mission Control).
    func nativeToggle() { super.toggleFullScreen(nil) }
    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53, let esc = onEscape { esc() } else { super.keyDown(with: e) }   // Esc
    }
}

/// The main window and its full screen. In full screen the window covers the display edge to edge,
/// so the song's moving gradient fills the strip beside the camera housing (it changes with every
/// song); the lyrics, logo and buttons move down below the housing. The menu bar and Dock hide and
/// come back when the pointer goes to them. After five seconds with the pointer still, the pointer
/// and the menu bar hide until it moves.
final class MainWindow: NSObject, NSWindowDelegate {
    let window: VesperWindow
    private let model: NowPlayingModel
    private var windowed: NSRect?
    private var idle: Timer?
    private var lastPointer = NSPoint(x: -1, y: -1)
    private var stillSince = Date()
    private var resting = false
    private var swapping = false
    static let restAfter: TimeInterval = 5

    var isWhole: Bool { window.whole }

    init(model: NowPlayingModel) {
        self.model = model
        window = VesperWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 860),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init()
        window.title = "Vesper"
        styleTitleBar()
        window.isMovableByWindowBackground = true
        window.backgroundColor = .black
        window.minSize = NSSize(width: 900, height: 560)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        window.tabbingMode = .disallowed
        window.delegate = self
        window.onToggle = { [weak self] in self?.toggle() }
        window.contentView = NSHostingView(rootView: RootView(model: model))
        model.onEscape = { [weak self] in
            guard let self, self.isWhole else { return }
            self.toggle()
        }
        window.onEscape = { [weak self, weak model] in
            guard let self, let model else { return }
            if model.scene.isZoomed { model.scene.resetView() } else if self.isWhole { self.toggle() }
        }
    }

    /// A see-through title bar over the scene; the green button is our full screen.
    private func styleTitleBar() {
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        if let zoom = window.standardWindowButton(.zoomButton) {
            zoom.target = self
            zoom.action = #selector(zoomButton)
        }
    }

    func show() {
        if !window.setFrameUsingName("Vesper main window") { window.center() }
        window.setFrameAutosaveName("Vesper main window")
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func zoomButton() { toggle() }

    func toggle() { isWhole ? leave() : enter() }

    private func enter() {
        guard let screen = window.screen ?? NSScreen.main else { return }
        windowed = window.frame
        window.setFrameAutosaveName("")                    // don't remember the full-screen frame
        window.whole = true
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
        window.styleMask.remove(.titled)                   // square corners, no buttons, never held under the menu bar
        window.isMovable = false
        window.hasShadow = false
        window.setFrame(screen.frame, display: true, animate: true)
        model.topInset = screen.safeAreaInsets.top
        lastPointer = NSEvent.mouseLocation
        stillSince = Date()
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.watchPointer() }
    }

    private func leave() {
        idle?.invalidate(); idle = nil
        wake()
        window.whole = false
        NSApp.presentationOptions = []
        window.styleMask.insert(.titled)
        styleTitleBar()
        window.isMovable = true
        window.hasShadow = true
        model.topInset = 0
        if let f = windowed { window.setFrame(f, display: true, animate: true) }
        window.setFrameAutosaveName("Vesper main window")
    }

    /// The display changed (another screen, a resolution): stay over the whole of it.
    func refit() {
        guard isWhole, let screen = window.screen ?? NSScreen.main else { return }
        window.setFrame(screen.frame, display: true)
        model.topInset = screen.safeAreaInsets.top
    }

    // MARK: Resting the pointer

    private func watchPointer() {
        let p = NSEvent.mouseLocation
        if p != lastPointer || NSEvent.pressedMouseButtons != 0 {
            lastPointer = p
            stillSince = Date()
            if resting { wake() }
            return
        }
        guard !resting, Date().timeIntervalSince(stillSince) >= Self.restAfter,
              NSApp.isActive, window.isKeyWindow, window.frame.contains(p) else { return }
        resting = true
        NSCursor.setHiddenUntilMouseMoves(true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]     // even if the pointer rests at the top
    }

    private func wake() {
        guard resting else { return }
        resting = false
        NSCursor.setHiddenUntilMouseMoves(false)
        if isWhole { NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar] }
    }

    // MARK: NSWindowDelegate

    func windowDidChangeScreen(_ notification: Notification) { refit() }
    func windowWillMiniaturize(_ notification: Notification) { if isWhole { leave() } }
    func windowWillClose(_ notification: Notification) {
        if isWhole { idle?.invalidate(); NSApp.presentationOptions = [] }
    }
    func windowDidResignKey(_ notification: Notification) { wake() }
    /// If macOS's own full screen came in by another route, swap it for ours.
    func windowDidEnterFullScreen(_ notification: Notification) {
        DispatchQueue.main.async { self.swapping = true; self.window.nativeToggle() }
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        guard swapping else { return }
        swapping = false
        DispatchQueue.main.async { if !self.isWhole { self.enter() } }
    }
}

// MARK: - Menus

enum Menus {
    static func build(target: AppDelegate) -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = m
            bar.addItem(holder)
            return m
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "",
                  _ mods: NSEvent.ModifierFlags = [.command], to t: AnyObject? = target) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = key.isEmpty ? [] : mods
            i.target = t
            return i
        }
        let arrowRight = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        let arrowLeft = String(UnicodeScalar(NSLeftArrowFunctionKey)!)

        _ = menu("Vesper", [
            item("About Vesper", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), to: NSApp),
            .separator(),
            item("Hide Vesper", #selector(NSApplication.hide(_:)), "h", to: NSApp),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], to: NSApp),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), to: NSApp),
            .separator(),
            item("Quit Vesper", #selector(NSApplication.terminate(_:)), "q", to: NSApp),
        ])
        _ = menu("View", [
            item("Enter Full Screen", #selector(AppDelegate.toggleWholeScreen), "f", [.command, .control]),
            .separator(),
            item("Zoom In", #selector(AppDelegate.zoomIn), "="),
            item("Zoom Out", #selector(AppDelegate.zoomOut), "-"),
            item("Back to the Normal View", #selector(AppDelegate.normalView), "0"),
            item("Ride a Dragon", #selector(AppDelegate.rideDragon), "r"),
            .separator(),
            item("Preview the Final Burst", #selector(AppDelegate.previewDrop), "d"),
            item("Preview the Ending Fire", #selector(AppDelegate.previewEnding), "e"),
            .separator(),
            item("Open Screen Saver Settings…", #selector(AppDelegate.screenSaverSettings)),
        ])
        _ = menu("Playback", [
            item("Play / Pause", #selector(AppDelegate.playPause), " ", []),
            item("Next Song", #selector(AppDelegate.nextSong), arrowRight),
            item("Previous Song", #selector(AppDelegate.previousSong), arrowLeft),
            .separator(),
            item("Shuffle", #selector(AppDelegate.shuffle)),
            item("Repeat", #selector(AppDelegate.cycleRepeat)),
        ])
        let window = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", to: nil),
            item("Zoom", #selector(NSWindow.zoom(_:)), to: nil),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), to: NSApp),
        ])
        NSApp.windowsMenu = window
        return bar
    }
}
