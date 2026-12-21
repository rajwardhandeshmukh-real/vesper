import AppKit
import Combine
import IOKit.pwr_mgt
import BloomCore

/// While a song plays and Vesper is on screen, the display stays on: no screen saver, no display
/// sleep, so the Mac never locks itself in the middle of a song. Pause the song, or hide, minimise or
/// cover Vesper, and the Mac sleeps and locks as it normally would. (Locking it yourself always works.)
final class KeepAwake {
    private let model: NowPlayingModel
    private weak var window: NSWindow?
    private var assertion: IOPMAssertionID = 0
    private var playing = false
    private var watching: Set<AnyCancellable> = []

    init(model: NowPlayingModel) { self.model = model }

    func watch(_ window: NSWindow) {
        self.window = window
        // `$isPlaying` reports the new value before the model stores it: use the reported one.
        model.$isPlaying.removeDuplicates().sink { [weak self] p in
            self?.playing = p
            self?.update()
        }.store(in: &watching)
        let centre = NotificationCenter.default
        let changes: [(Notification.Name, AnyObject?)] = [
            (NSWindow.didChangeOcclusionStateNotification, window),
            (NSWindow.didMiniaturizeNotification, window),
            (NSWindow.didDeminiaturizeNotification, window),
            (NSApplication.didHideNotification, nil),
            (NSApplication.didUnhideNotification, nil),
        ]
        for (name, object) in changes {
            centre.publisher(for: name, object: object).sink { [weak self] _ in self?.update() }.store(in: &watching)
        }
        update()
    }

    private func update() {
        let onScreen = window.map { $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? false
        let want = playing && onScreen && !NSApp.isHidden
        if want, assertion == 0 {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "Vesper is playing a song" as CFString, &id) == kIOReturnSuccess {
                assertion = id
            }
        } else if !want, assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }
}
