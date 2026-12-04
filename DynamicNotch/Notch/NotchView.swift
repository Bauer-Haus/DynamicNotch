//
//  NotchView.swift
//  DynamicNotch
//
//  The notch itself: its black shape, size and open/close animations. Shows the closed
//  player or the open player. Sizes come from NotchGeometry; hover and gestures are in
//  NotchView+Interaction.
//

import Defaults
import SwiftUI

@MainActor
struct NotchView: View {
    @EnvironmentObject var vm: NotchViewModel

    @ObservedObject var coordinator = NotchCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared

    // Interaction state, used by NotchView+Interaction.
    @State var hoverTask: Task<Void, Never>?
    @State var isHovering: Bool = false
    @State var gestureProgress: CGFloat = .zero
    @State var haptics: Bool = false
    /// One track change per swipe, however far it goes.
    @State var mediaSwipeHandled = false

    @Namespace var albumArtNamespace

    @Default(.enableGestures) var enableGestures
    @Default(.closeGestureEnabled) var closeGestureEnabled
    @Default(.mediaSwipeGestures) var mediaSwipeGestures
    @Default(.islandHidesWhenIdle) var islandHidesWhenIdle
    /// The open island's height, measured, so a close can start its bottom from there.
    @State private var openIslandHeight: CGFloat = openNotchHeight
    /// The bottom edge's trip on the current close, and its progress (one per close, animated on
    /// `closeBottomAnimation`). The sides still follow the layout.
    @State private var closeBottomTravel: NotchShape.BottomTravel?
    @State private var closeBottomProgress: CGFloat = 0
    /// `hasMusic` as the closed notch shows it: set a moment after it changes when music
    /// stops, so the closed player first learns that it's leaving with the music.
    @State private var shownMusic: Bool?
    /// The closed player is leaving because the music stopped (not for an open): it shrinks
    /// and fades with the pill, instead of waiting for the open player to take over. A removed
    /// view leaves with the transition it last had, so this is set before it's removed.
    @State private var closedPlayerLeavesWithMusic = false

    /// Closing is one eased curve for the whole notch...
    private static let closeDuration = 0.4
    private let closeAnimation = Animation.timingCurve(0.25, 0.1, 0.25, 1.0, duration: closeDuration)
    /// ...except the bottom, which travels 2-4x as far as each side (~186 pt against 46-63 pt).
    /// On the same curve its last points of movement were still visible after the sides looked
    /// done. On this slightly shorter one, both are within ~2 pt of the end at the same moment.
    private let closeBottomAnimation = Animation.timingCurve(0.25, 0.1, 0.25, 1.0, duration: 0.35)

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    private var isOpen: Bool { vm.notchState == .open }

    private var geometry: NotchGeometry {
        NotchGeometry(
            style: vm.style, isOpen: isOpen,
            closedHeight: vm.effectiveClosedNotchHeight, closedWidth: vm.closedNotchSize.width,
            showsClosedPlayer: showsClosedPlayer)
    }

    private var currentNotchShape: NotchShape {
        NotchShape(
            topCornerRadius: geometry.topCornerRadius,
            bottomCornerRadius: geometry.bottomCornerRadius,
            bottomTravel: isOpen ? nil : closeBottomTravel,
            bottomProgress: closeBottomProgress,
            island: geometry.isIsland
        )
    }

    /// Music is playing, or paused less than the wait interval ago, and the closed player is on.
    private var hasMusic: Bool {
        (musicManager.isPlaying || !musicManager.isPlayerIdle) && coordinator.musicLiveActivityEnabled
    }

    private var musicShown: Bool { shownMusic ?? hasMusic }

    /// When music stops, first mark the closed player as leaving with it, then remove it.
    private func musicChanged(_ playing: Bool) {
        if playing {
            closedPlayerLeavesWithMusic = false
            withAnimation(.smooth) { shownMusic = true }
        } else {
            closedPlayerLeavesWithMusic = !isOpen
            DispatchQueue.main.async {
                withAnimation(.smooth) { shownMusic = hasMusic }
            }
        }
    }

    /// The closed island leaves the screen in a full-screen app, and (if set) while nothing
    /// is playing: there's no camera on an external display for an empty pill to hide.
    private var islandHidden: Bool {
        guard vm.style.isIsland, !isOpen else { return false }
        if vm.effectiveClosedNotchHeight == 0 { return true }
        return islandHidesWhenIdle && !musicShown
    }

    /// The closed notch shows the cover and waveform: music is playing (or just paused), and
    /// a close from open has finished shrinking to the bare notch.
    private var showsClosedPlayer: Bool {
        !isOpen && !vm.closedPlayerHeld && musicShown && !vm.hideOnClosed
    }

    /// A swipe in progress shrinks or grows the notch a little.
    private var gestureScale: CGFloat {
        guard gestureProgress != 0 else { return 1.0 }
        return max(0.6, 1.0 + gestureProgress * 0.01)
    }

    var body: some View {
        let geometry = self.geometry
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout(geometry)
                    .frame(alignment: .top)
                    .padding(.horizontal, geometry.horizontalInset)
                    // Open: the margins of Apple's MacBook island.
                    .padding(.horizontal, isOpen ? OpenPlayer.sideInset : 0)
                    .padding(.bottom, isOpen ? OpenPlayer.bottomInset : 0)
                    .background(.black)
                    .clipShape(currentNotchShape)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if isOpen { openIslandHeight = height }
                    }
                    .overlay(alignment: .top) {
                        // Seals the notch to the top edge; the island doesn't touch it.
                        if !geometry.isIsland {
                            Rectangle()
                                .fill(.black)
                                .frame(height: 1)
                                .padding(.horizontal, geometry.topCornerRadius)
                        }
                    }
                    // Open: the iPhone's faint shadow, fitted to its screenshots (darkens the
                    // background ~40% at the edge, fading out by ~40 pt). Closed: a small hover shadow.
                    .shadow(
                        color: isOpen ? .black.opacity(0.85)
                            : isHovering ? .black.opacity(0.7) : .clear,
                        radius: isOpen ? OpenPlayer.shadowRadius : 6
                    )
                    .padding(.bottom, vm.effectiveClosedNotchHeight == 0 ? 10 : 0)
                
                mainLayout
                    // Top-aligned: content taller than this frame used to be centred, which pushed the
                    // open notch ~7 pt above the screen and hid its top corners.
                    // The window is wider than the island (room for its shadow), so pin the open width.
                    .frame(
                        width: isOpen ? vm.notchSize.width : nil,
                        height: isOpen ? vm.notchSize.height : nil,
                        alignment: .top
                    )
                    // The island floats a few points below the top edge. Inside the hover area,
                    // so pushing the pointer to the top of the screen still reaches it.
                    .padding(.top, geometry.topGap)
                    .opacity(islandHidden ? 0 : 1)
                    // Opening and closing share one eased curve, not a spring. Measured frame by
                    // frame on a recording: a no-bounce spring crawled over its last pixels (top
                    // corners ~55 ms late, a visible adjustment); a slightly bouncy one went 1 px
                    // too far and came back (a twitch). This never overshoots, every part lands
                    // within one frame of the others, and it settles in ~0.37 s.
                    .animation(closeAnimation, value: vm.notchState)
                    .animation(.smooth, value: gestureProgress)
                    .animation(.smooth, value: islandHidden)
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
                    .onAppear { shownMusic = hasMusic }
                    .onChange(of: hasMusic) { _, playing in musicChanged(playing) }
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
                        .frame(width: geometry.chinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: windowSize.width, maxHeight: windowSize.height, alignment: .top)
        .compositingGroup()
        .scaleEffect(x: gestureScale, y: gestureScale, anchor: .top)
        .animation(.smooth, value: gestureProgress)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
    }

    @ViewBuilder
    func NotchLayout(_ geometry: NotchGeometry) -> some View {
        // No default 8 pt gap between the space under the camera and the player.
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading) {
                if showsClosedPlayer {
                    ClosedPlayerView(
                        geometry: geometry, namespace: albumArtNamespace,
                        isHovering: isHovering, gestureProgress: gestureProgress)
                        .frame(alignment: .center)
                        // Grows out of the bare notch (after a close has shrunk it, or when music
                        // starts). Stays solid on top while the open player fades in underneath:
                        // two half-faded copies of the cover made the art go grey. On an open it
                        // leaves once the player has fully faded and scaled in. Opened while it
                        // was still growing out (unlinked, so it can't morph), it fades at once.
                        // When the music stops it shrinks and fades with the pill, the way it grew
                        // in: waiting, it showed inside the capsule's closed pill for a moment.
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.6).combined(with: .opacity),
                            removal: closedPlayerLeavesWithMusic
                                ? .scale(scale: 0.6).combined(with: .opacity)
                                : .opacity.animation(
                                    .easeOut(duration: 0.1).delay(vm.closedPlayerGrowing ? 0 : 0.35))
                        ))
                } else if isOpen {
                    // The open player starts below the menu bar (or the camera housing).
                    // The island has no camera: just its margin above the art.
                    Color.clear
                        .frame(height: geometry.openTopInset)
                } else {
                    Rectangle().fill(.clear).frame(
                        width: geometry.idleContentWidth,
                        height: vm.effectiveClosedNotchHeight)
                }
            }
            .zIndex(2)
            if isOpen {
                NotchHomeView(albumArtNamespace: albumArtNamespace)
                .transition(
                    .scale(scale: 0.8, anchor: .top)
                    .combined(with: .opacity)
                    .animation(.smooth(duration: 0.25))
                )
                .zIndex(1)
                .allowsHitTesting(isOpen)
                .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
            }
        }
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
}

#Preview {
    let vm = NotchViewModel()
    vm.open()
    return NotchView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}
