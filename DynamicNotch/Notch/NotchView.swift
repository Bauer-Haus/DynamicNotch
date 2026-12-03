//
//  NotchView.swift
//  DynamicNotch
//
//  The notch itself: its black shape, size and open/close animations, hover and gestures.
//  Shows the closed player or the open player.
//

import AVFoundation
import Combine
import Defaults
import SwiftUI

@MainActor
struct NotchView: View {
    @EnvironmentObject var vm: NotchViewModel

    @ObservedObject var coordinator = NotchCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false

    @State private var gestureProgress: CGFloat = .zero

    @State private var haptics: Bool = false

    @Namespace var albumArtNamespace

    @Default(.enableGestures) var enableGestures
    @Default(.closeGestureEnabled) var closeGestureEnabled
    @Default(.mediaSwipeGestures) var mediaSwipeGestures
    @Default(.closedWaveformStillUntilHovered) var closedWaveformStillUntilHovered
    @Default(.islandHidesWhenIdle) var islandHidesWhenIdle
    /// One track change per swipe, however far it goes.
    @State private var mediaSwipeHandled = false
    /// The open island's height, measured, so a close can start its bottom from there.
    @State private var openIslandHeight: CGFloat = openNotchHeight
    /// The bottom edge's trip on the current close, and its progress (one per close, animated on
    /// `closeBottomAnimation`). The sides still follow the layout.
    @State private var closeBottomTravel: NotchShape.BottomTravel?
    @State private var closeBottomProgress: CGFloat = 0

    /// Closing is one eased curve for the whole notch...
    private static let closeDuration = 0.4
    private let closeAnimation = Animation.timingCurve(0.25, 0.1, 0.25, 1.0, duration: closeDuration)
    /// ...except the bottom, which travels 2-4x as far as each side (~186 pt against 46-63 pt).
    /// On the same curve its last points of movement were still visible after the sides looked
    /// done. On this slightly shorter one, both are within ~2 pt of the end at the same moment.
    private let closeBottomAnimation = Animation.timingCurve(0.25, 0.1, 0.25, 1.0, duration: 0.35)

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    private let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    private let extendedHoverPadding: CGFloat = 30
    private let zeroHeightHoverPadding: CGFloat = 10

    /// A floating island (displays without a notch) rather than a notch from the top edge.
    private var isIsland: Bool { vm.style == .island }

    /// The closed island's height: Apple's pill is 2 pt taller with the player in it.
    private var islandClosedHeight: CGFloat {
        showsClosedPlayer ? IslandSizes.playerHeight : IslandSizes.closedHeight
    }

    /// Height of the closed player row: the island's pill, or the notch.
    private var closedPlayerHeight: CGFloat {
        isIsland ? IslandSizes.playerHeight : vm.effectiveClosedNotchHeight
    }

    private var topCornerRadius: CGFloat {
        if isIsland { return 0 }
        return vm.notchState == .open
                ? cornerRadiusInsets.opened.top
                : cornerRadiusInsets.closed.top
    }

    private var bottomCornerRadius: CGFloat {
        if isIsland {
            // Closed: a capsule.
            return vm.notchState == .open ? IslandSizes.openCornerRadius : islandClosedHeight / 2
        }
        return vm.notchState == .open
            ? cornerRadiusInsets.opened.bottom
            : cornerRadiusInsets.closed.bottom
    }

    private var currentNotchShape: NotchShape {
        NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius,
            bottomTravel: vm.notchState == .closed ? closeBottomTravel : nil,
            bottomProgress: closeBottomProgress,
            island: isIsland
        )
    }

    /// Side padding of the notch's content: room for the top corners when open, the bottom
    /// corners when closed. The island has no top corners, and the closed pill's cover and
    /// waveform sit close to its ends like Apple's.
    private var horizontalInset: CGFloat {
        if isIsland {
            return vm.notchState == .open ? 0 : IslandSizes.closedSideInset
        }
        return vm.notchState == .open
            ? cornerRadiusInsets.opened.top
            : cornerRadiusInsets.closed.bottom
    }

    /// Spacing between the closed player's cover, middle and waveform.
    private static let closedPlayerSpacing: CGFloat = 8

    /// Width between the closed cover and waveform: the camera notch, or on the island enough
    /// to make Apple's 133 pt pill.
    private var closedPlayerMiddleWidth: CGFloat {
        if isIsland {
            return max(0, IslandSizes.playerWidth - IslandSizes.closedArtInset
                - IslandSizes.closedWaveformInset
                - closedArtSize - visualizerWidth - 2 * Self.closedPlayerSpacing)
        }
        return vm.closedNotchSize.width + -cornerRadiusInsets.closed.top
    }

    /// The closed island leaves the screen in a full-screen app, and (if set) while nothing
    /// is playing: there's no camera on an external display for an empty pill to hide.
    private var islandHidden: Bool {
        guard isIsland, vm.notchState == .closed else { return false }
        if vm.effectiveClosedNotchHeight == 0 { return true }
        let hasMusic = (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled
        return islandHidesWhenIdle && !hasMusic
    }

    /// The closed notch shows the cover and waveform: music is playing (or just paused), and
    /// a close from open has finished shrinking to the bare notch.
    private var showsClosedPlayer: Bool {
        vm.notchState == .closed && !vm.closedPlayerHeld
            && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
    }

    /// The closed cover's and waveform's link to the open player's, cut while they grow out
    /// of the bare notch after a close.
    private func closedID(_ id: String) -> String {
        vm.closedPlayerGrowing ? id + ".growing" : id
    }

    /// Width of the visualizer slot on the right of the closed notch: the album-art square.
    /// The bars are as tall as the art and, at Apple's proportions, ~0.94 of that wide.
    private var visualizerWidth: CGFloat {
        if isIsland { return IslandSizes.closedWaveformSize.width }
        return max(0, vm.effectiveClosedNotchHeight - 12)
    }

    /// Height of the closed waveform: the art's on the notch, shorter on the island.
    private var visualizerHeight: CGFloat {
        if isIsland { return IslandSizes.closedWaveformSize.height }
        return max(0, vm.effectiveClosedNotchHeight - 12)
    }

    /// Side of the closed cover square.
    private var closedArtSize: CGFloat {
        isIsland ? IslandSizes.closedArtSize : max(0, vm.effectiveClosedNotchHeight - 12)
    }

    private var computedChinWidth: CGFloat {
        var chinWidth: CGFloat = vm.closedNotchSize.width

        if showsClosedPlayer {
            chinWidth += (max(0, vm.effectiveClosedNotchHeight - 12) + visualizerWidth + 20)
        }

        return chinWidth
    }

    var body: some View {
        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard gestureProgress != 0 else { return 1.0 }
            let scaleFactor = 1.0 + gestureProgress * 0.01
            return max(0.6, scaleFactor)
        }()
        
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .frame(alignment: .top)
                    .padding(.horizontal, horizontalInset)
                    // Open: the margins of Apple's MacBook island.
                    .padding(.horizontal, vm.notchState == .open ? OpenPlayer.sideInset : 0)
                    .padding(.bottom, vm.notchState == .open ? OpenPlayer.bottomInset : 0)
                    .background(.black)
                    .clipShape(currentNotchShape)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if vm.notchState == .open { openIslandHeight = height }
                    }
                    .overlay(alignment: .top) {
                        // Seals the notch to the top edge; the island doesn't touch it.
                        if !isIsland {
                            Rectangle()
                                .fill(.black)
                                .frame(height: 1)
                                .padding(.horizontal, topCornerRadius)
                        }
                    }
                    // Open: the iPhone's faint shadow, fitted to its screenshots (darkens the
                    // background ~40% at the edge, fading out by ~40 pt). Closed: a small hover shadow.
                    .shadow(
                        color: vm.notchState == .open ? .black.opacity(0.85)
                            : isHovering ? .black.opacity(0.7) : .clear,
                        radius: vm.notchState == .open ? OpenPlayer.shadowRadius
                            : 6
                    )
                    .padding(
                        .bottom,
                        vm.effectiveClosedNotchHeight == 0 ? 10 : 0
                    )
                
                mainLayout
                    // Top-aligned: content taller than this frame used to be centred, which pushed the
                    // open notch ~7 pt above the screen and hid its top corners.
                    // The window is wider than the island (room for its shadow), so pin the open width.
                    .frame(
                        width: vm.notchState == .open ? vm.notchSize.width : nil,
                        height: vm.notchState == .open ? vm.notchSize.height : nil,
                        alignment: .top
                    )
                    // The island floats a few points below the top edge. Inside the hover area,
                    // so pushing the pointer to the top of the screen still reaches it.
                    .padding(.top, !isIsland ? 0
                        : vm.notchState == .open ? IslandSizes.openTopGap
                        : IslandSizes.closedTopGap(height: islandClosedHeight))
                    .opacity(islandHidden ? 0 : 1)
                    .conditionalModifier(true) { view in
                        // Opening and closing share one eased curve, not a spring. Measured frame by
                        // frame on a recording: a no-bounce spring crawled over its last pixels (top
                        // corners ~55 ms late, a visible adjustment); a slightly bouncy one went 1 px
                        // too far and came back (a twitch). This never overshoots, every part lands
                        // within one frame of the others, and it settles in ~0.37 s.
                        return view
                            .animation(closeAnimation, value: vm.notchState)
                            .animation(.smooth, value: gestureProgress)
                            .animation(.smooth, value: islandHidden)
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        handleHover(hovering)
                    }
                    .onTapGesture {
                        doOpen()
                    }
                    .conditionalModifier(enableGestures) { view in
                        view
                            .panGesture(direction: .down) { translation, phase in
                                handleDownGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(closeGestureEnabled && enableGestures) { view in
                        view
                            .panGesture(direction: .up) { translation, phase in
                                handleUpGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(mediaSwipeGestures && enableGestures) { view in
                        view
                            .panGesture(direction: .left) { translation, phase in
                                handleMediaSwipe(translation: translation, phase: phase, next: true)
                            }
                            .panGesture(direction: .right) { translation, phase in
                                handleMediaSwipe(translation: translation, phase: phase, next: false)
                            }
                    }
                    .onChange(of: vm.notchState) { _, newState in
                        bringBottomInFaster(newState)
                        if newState == .closed && isHovering {
                            withAnimation {
                                isHovering = false
                            }
                        }
                    }
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .contextMenu {
                        Button("Settings") {
                            DispatchQueue.main.async {
                                SettingsWindowController.shared.showWindow()
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
                    }
                if vm.chinHeight > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: computedChinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: windowSize.width, maxHeight: windowSize.height, alignment: .top)
        .compositingGroup()
        .scaleEffect(
            x: gestureScale,
            y: gestureScale,
            anchor: .top
        )
        .animation(.smooth, value: gestureProgress)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
    }

    @ViewBuilder
    func NotchLayout() -> some View {
        // No default 8 pt gap between the space under the camera and the player.
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading) {
                if showsClosedPlayer {
                    MusicLiveActivity()
                        .frame(alignment: .center)
                        // Grows out of the bare notch (after a close has shrunk it, or when music
                        // starts). Stays solid on top while the open player fades in underneath:
                        // two half-faded copies of the cover made the art go grey. On an open it
                        // leaves once the player has fully faded and scaled in. Opened while it
                        // was still growing out (unlinked, so it can't morph), it fades at once.
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.6).combined(with: .opacity),
                            removal: .opacity.animation(
                                .easeOut(duration: 0.1).delay(vm.closedPlayerGrowing ? 0 : 0.35))
                        ))
                } else if vm.notchState == .open {
                    // The open player starts below the menu bar (or the camera housing).
                    // The island has no camera: just its margin above the art.
                    Color.clear
                        .frame(height: isIsland ? IslandSizes.openTopInset : max(24, vm.effectiveClosedNotchHeight))
                } else {
                    Rectangle().fill(.clear).frame(
                        width: isIsland
                            ? IslandSizes.idleWidth - 2 * IslandSizes.closedSideInset
                            : vm.closedNotchSize.width - 20,
                        height: vm.effectiveClosedNotchHeight)
                }
            }
            .zIndex(2)
            if vm.notchState == .open {
                NotchHomeView(albumArtNamespace: albumArtNamespace)
                .transition(
                    .scale(scale: 0.8, anchor: .top)
                    .combined(with: .opacity)
                    .animation(.smooth(duration: 0.25))
                )
                .zIndex(1)
                .allowsHitTesting(vm.notchState == .open)
                .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
            }
        }
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack(spacing: isIsland ? Self.closedPlayerSpacing : nil) {
            Image(nsImage: musicManager.displayedAlbumArt)
                .resizable()
                .clipped()
                .clipShape(
                    AlbumArtShape()
                )
                .matchedGeometryEffect(id: closedID("albumArt"), in: albumArtNamespace)
                .frame(width: closedArtSize, height: closedArtSize)
                .padding(.leading, isIsland ? IslandSizes.closedArtInset - IslandSizes.closedSideInset : 0)

            // Clear, not black: the notch is already black here, and a black fill sat on top
            // of the cover's corner while it shrank in from the open player.
            Color.clear
                .frame(width: closedPlayerMiddleWidth)

            HStack {
                // Like the iPhone: the bars are windows onto blurred album art. Optionally, like
                // Apple's MacBook island, they hold still until the pointer is over the notch.
                AlbumWaveform(width: visualizerWidth, height: visualizerHeight,
                              isResting: closedWaveformStillUntilHovered && !isHovering,
                              fillsWidth: isIsland)
                    .matchedGeometryEffect(id: closedID("spectrum"), in: albumArtNamespace)
                    .frame(width: visualizerWidth, height: visualizerHeight)
            }
            .frame(
                width: max(
                    0,
                    visualizerWidth
                        + gestureProgress / 2
                ),
                height: closedArtSize,
                alignment: .center
            )
            .padding(.trailing, isIsland ? IslandSizes.closedWaveformInset - IslandSizes.closedSideInset : 0)
        }
        .frame(
            height: closedPlayerHeight,
            alignment: .center
        )
    }

    /// On a close, run the bottom edge on `closeBottomAnimation`, from the open island's bottom
    /// to the closed height, and hold it there until the rest of the notch lands too (handing
    /// back earlier dropped the bottom ~1 pt and pulled it up again). Nothing animatable jumps:
    /// the trip is the progress counting up by one.
    private func bringBottomInFaster(_ state: NotchState) {
        guard state == .closed, vm.effectiveClosedNotchHeight > 0 else {
            closeBottomTravel = nil
            return
        }
        let start = closeBottomProgress.rounded(.up)
        closeBottomTravel = .init(from: openIslandHeight, to: vm.effectiveClosedNotchHeight, start: start)
        withAnimation(closeBottomAnimation) { closeBottomProgress = start + 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.closeDuration + 0.1) {
            if closeBottomTravel?.start == start { closeBottomTravel = nil }
        }
    }

    private func doOpen() {
        withAnimation(animationSpring) {
            vm.open()
        }
    }

    // MARK: - Hover Management

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()
        
        if hovering {
            withAnimation(animationSpring) {
                isHovering = true
            }
            
            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }
            
            guard vm.notchState == .closed,
                  Defaults[.openNotchOnHover] else { return }
            
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering else { return }
                    
                    self.doOpen()
                }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }
                    
                    if self.vm.notchState == .open {
                        self.vm.close()
                    }
                }
            }
        }
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            doOpen()
        }
    }

    /// Swipe left for the next track, right for the previous one, while the notch is open.
    private func handleMediaSwipe(translation: CGFloat, phase: NSEvent.Phase, next: Bool) {
        guard vm.notchState == .open else { return }
        if phase == .ended {
            mediaSwipeHandled = false
            return
        }
        // Half the open/close distance: sideways swipes are shorter than vertical ones.
        guard !mediaSwipeHandled, translation > Defaults[.gestureSensitivity] / 2 else { return }
        mediaSwipeHandled = true
        if next {
            MusicManager.shared.nextTrack()
        } else {
            MusicManager.shared.previousTrack()
        }
        if Defaults[.enableHaptics] {
            haptics.toggle()
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .open else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            gestureProgress = .zero
            vm.close()

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }
}



#Preview {
    let vm = NotchViewModel()
    vm.open()
    return NotchView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}
