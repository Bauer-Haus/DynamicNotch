//
//  NotchViewModel.swift
//  DynamicNotch
//
//  One notch's state (open or closed, its size, which screen) and the open and close
//  actions.
//

import Combine
import Defaults
import SwiftUI

class NotchViewModel: NSObject, ObservableObject {
    @ObservedObject var coordinator = NotchCoordinator.shared
    @ObservedObject var detector = FullscreenMediaDetector.shared

    let animationLibrary: NotchAnimations = .init()
    let animation: Animation?

    @Published var contentType: ContentType = .normal
    @Published private(set) var notchState: NotchState = .closed

    var cancellables: Set<AnyCancellable> = []
    
    @Published var hideOnClosed: Bool = true

    /// Like the iPhone's Dynamic Island: a close shrinks the open notch all the way to the bare
    /// notch first, and only then does the closed player (cover and waveform) grow out of it.
    /// True while that shrink runs.
    @Published private(set) var closedPlayerHeld = false
    /// True while the closed player grows out after that. Its cover and waveform are unlinked
    /// from the open player's then: linked, they slid up from where the open ones had been.
    @Published private(set) var closedPlayerGrowing = false
    private var closeID = 0
    /// Whether this open's cover and waveform morph out of the closed player's. Only when the
    /// closed player was showing and linked: reopening during a close (before it came back, or
    /// while it grows out unlinked) has nothing to morph from, and the open player's own copy
    /// waiting for one left them hidden for a moment, then snapping in.
    @Published private(set) var openMorphsFromClosedPlayer = true
    /// The close takes 0.4 s but is within a few points of the bare notch by ~0.28 s, so the
    /// player starts then: any later and the bare notch sits there for a beat.
    private static let closedPlayerDelay: TimeInterval = 0.28
    static let closedPlayerSpring = Animation.spring(response: 0.35, dampingFraction: 0.8)

    /// Music is playing (or just paused) as the closed notch shows it. When the music stops
    /// while closed, this stays true until the cover and waveform have faded out, so the pill
    /// only shrinks once they're gone: removed at once, they showed for a moment in the
    /// shrinking capsule.
    @Published private(set) var musicShown = false
    /// The closed player's cover and waveform are fading out because the music stopped.
    @Published private(set) var closedPlayerFadingOut = false
    static let closedPlayerFadeOut: TimeInterval = 0.15
    private var musicChangeID = 0

    @Published var edgeAutoOpenActive: Bool = false

    @Published var screenUUID: String?

    @Published var notchSize: CGSize = getClosedNotchSize()
    @Published var closedNotchSize: CGSize = getClosedNotchSize()
    /// A notch hanging from the top edge, or a floating island (displays without a notch).
    @Published private(set) var style: NotchStyle = .notch
    
    deinit {
        destroy()
    }

    func destroy() {
        cancellables.forEach { $0.cancel() }
        cancellables.removeAll()
    }

    init(screenUUID: String? = nil) {
        animation = animationLibrary.animation

        super.init()
        
        self.screenUUID = screenUUID
        style = NotchStyle.current(screenUUID: screenUUID)
        notchSize = getClosedNotchSize(screenUUID: screenUUID)
        closedNotchSize = notchSize

        setupDetectorObserver()

        // A new open width applies straight away, even with the notch open.
        Defaults.publisher(.openNotchWidth, options: [])
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSizes() }
            .store(in: &cancellables)
        // So does switching displays without a notch between the notch and the island.
        Defaults.publisher(.externalDisplayStyle, options: [])
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSizes() }
            .store(in: &cancellables)
    }
    
    private func setupDetectorObserver() {
        // Publisher for the user’s fullscreen detection setting
        let enabledPublisher = Defaults
            .publisher(.hideNotchOption)
            .map(\.newValue)
            .map { $0 != .never }
            .removeDuplicates()

        // Publisher for the current screen UUID (non-nil, distinct)
        let screenPublisher = $screenUUID
            .compactMap { $0 }
            .removeDuplicates()

        // Publisher for fullscreen status dictionary
        let fullscreenStatusPublisher = detector.$fullscreenStatus
            .removeDuplicates()

        // Combine all three: screen UUID, fullscreen status, and enabled setting
        Publishers.CombineLatest3(screenPublisher, fullscreenStatusPublisher, enabledPublisher)
            .map { screenUUID, fullscreenStatus, enabled in
                let isFullscreen = fullscreenStatus[screenUUID] ?? false
                return enabled && isFullscreen
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] shouldHide in
                withAnimation(.smooth) {
                    self?.hideOnClosed = shouldHide
                }
            }
            .store(in: &cancellables)
    }

    /// This notch's screen, if it's still connected.
    private var screen: NSScreen? { screenUUID.flatMap { NSScreen.screen(withUUID: $0) } }

    /// The closed height, or 0 while hidden by a full-screen app on a screen without a notch.
    var effectiveClosedNotchHeight: CGFloat {
        let noNotchAndFullscreen = hideOnClosed && !(screen?.hasCameraNotch ?? false)
        return noNotchAndFullscreen ? 0 : closedNotchSize.height
    }

    /// A black strip under the closed notch down to the bottom of the menu bar, when the
    /// notch is shorter than the menu bar.
    var chinHeight: CGFloat {
        guard let screen, notchState == .closed, style == .notch else { return 0 }
        let currentHeight = effectiveClosedNotchHeight
        if currentHeight == 0 { return 0 }
        return max(0, screen.menuBarHeight - currentHeight)
    }

    
    func isMouseHovering(position: NSPoint = NSEvent.mouseLocation) -> Bool {
        let screenFrame = getScreenFrame(screenUUID)
        if let frame = screenFrame {
            
            // The island floats below the top edge; the gap above it counts too, so pushing
            // the pointer to the top of the screen still reaches it.
            let gap = style.isIsland ? IslandSizes.topGap(open: notchState == .open) : 0
            let baseY = frame.maxY - gap - notchSize.height
            let baseX = frame.midX - notchSize.width / 2
            
            return position.y >= baseY && position.x >= baseX && position.x <= baseX + notchSize.width
        }
        
        return false
    }

    /// Measures the closed notch again (after a screen or setting change) and keeps the current
    /// size in step: the open size if open, the closed size if closed.
    func refreshSizes() {
        style = NotchStyle.current(screenUUID: screenUUID)
        closedNotchSize = getClosedNotchSize(screenUUID: screenUUID)
        notchSize = notchState == .open ? openNotchSize(style: style) : closedNotchSize
    }

    func open() {
        if notchState == .closed {
            openMorphsFromClosedPlayer = !closedPlayerHeld && !closedPlayerGrowing
        }
        closeID += 1
        closedPlayerHeld = false
        closedPlayerGrowing = false
        style = NotchStyle.current(screenUUID: screenUUID)
        self.notchSize = openNotchSize(style: style)
        self.notchState = .open
        
        // Force music information update when notch is opened
        MusicManager.shared.forceUpdate()
    }

    func close() {
        if notchState == .open {
            closeID += 1
            let id = closeID
            closedPlayerHeld = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.closedPlayerDelay) { [weak self] in
                guard let self, self.closeID == id else { return }
                self.closedPlayerGrowing = true
                withAnimation(Self.closedPlayerSpring) { self.closedPlayerHeld = false }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    guard let self, self.closeID == id else { return }
                    self.closedPlayerGrowing = false
                }
            }
        }
        style = NotchStyle.current(screenUUID: screenUUID)
        self.notchSize = getClosedNotchSize(screenUUID: self.screenUUID)
        self.closedNotchSize = self.notchSize
        self.notchState = .closed
        self.edgeAutoOpenActive = false
    }

    /// The music started or stopped (after the wait interval). Started: the closed player
    /// grows in. Stopped while closed: it fades out first, then the pill shrinks.
    func musicChanged(_ playing: Bool, fadeOut: TimeInterval = closedPlayerFadeOut) {
        musicChangeID += 1
        if playing {
            withAnimation(.smooth) {
                closedPlayerFadingOut = false
                musicShown = true
            }
        } else if notchState == .open || !musicShown {
            closedPlayerFadingOut = false
            musicShown = false
        } else {
            let id = musicChangeID
            withAnimation(.easeOut(duration: fadeOut)) { closedPlayerFadingOut = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + fadeOut) { [weak self] in
                guard let self, self.musicChangeID == id else { return }
                withAnimation(.smooth) { self.musicShown = false }
            }
        }
    }

    /// Closes the notch and opens the full-screen visualizer on this notch's display.
    func openVisualizer() {
        close()
        VisualizerWindowController.shared.show(on: screen)
    }

    /// Closes the notch and opens Album Flow on this notch's display.
    func openAlbumFlow() {
        close()
        AlbumFlowWindowController.shared.show(on: screen)
    }

    /// After the window moved or a size setting changed: a closed notch takes its new closed
    /// size; an open one stays open at its new size.
    func resizeInPlace() {
        if notchState == .closed { close() } else { refreshSizes() }
    }
}
