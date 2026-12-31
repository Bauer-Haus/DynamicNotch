//
//  NotchView.swift
//  DynamicNotch
//
//  The notch itself: decides what it should look like now (its pose) and takes the pointer.
//  NotchMotion animates from one pose to the next and NotchStage draws it. Sizes come from
//  NotchGeometry; hover and gestures are in NotchView+Interaction.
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
    /// Whether the notch was closed when the mouse button went down; nil while it's up.
    @State var pressBeganClosed: Bool?
    /// One track change per swipe, however far it goes.
    @State var mediaSwipeHandled = false

    @Default(.enableGestures) var enableGestures
    @Default(.closeGestureEnabled) var closeGestureEnabled
    @Default(.mediaSwipeGestures) var mediaSwipeGestures
    @Default(.islandHidesWhenIdle) var islandHidesWhenIdle
    @Default(.closedWaveformStillUntilHovered) var closedWaveformStillUntilHovered
    /// The open player's height, measured: it depends on the controls chosen.
    @State private var playerHeight: CGFloat = OpenPlayer.usualHeight

    /// The small stretch that follows a swipe, before it opens or closes the notch.
    private static let swipeSpring = Animation.interactiveSpring(response: 0.3, dampingFraction: 0.9)

    private var isOpen: Bool { vm.notchState == .open }

    private var geometry: NotchGeometry {
        NotchGeometry(
            style: vm.style, isOpen: isOpen,
            closedHeight: vm.effectiveClosedNotchHeight, closedWidth: vm.closedNotchSize.width,
            showsClosedPlayer: vm.showsClosedPlayer)
    }

    /// Music is playing, or paused less than the wait interval ago, and the closed player is on.
    private var hasMusic: Bool {
        (musicManager.isPlaying || !musicManager.isPlayerIdle) && coordinator.musicLiveActivityEnabled
    }

    /// The closed island leaves the screen in a full-screen app, and (if set) while nothing
    /// is playing: there's no camera on an external display for an empty pill to hide.
    private var islandHidden: Bool {
        guard vm.style.isIsland, !isOpen else { return false }
        if vm.effectiveClosedNotchHeight == 0 { return true }
        return islandHidesWhenIdle && !vm.musicShown
    }

    /// How the notch should look now. Any change to it is one move of the whole notch.
    private func pose(_ geometry: NotchGeometry) -> NotchPose {
        let size = geometry.outlineSize(playerHeight: playerHeight)
        var pose = NotchPose()
        pose.width = size.width
        pose.height = size.height
        pose.topGap = geometry.topGap
        pose.topRadius = geometry.topCornerRadius
        pose.bottomRadius = geometry.bottomCornerRadius
        // Open: the iPhone's faint shadow, fitted to its screenshots (darkens the background
        // ~40% at the edge, fading out by ~40 pt). Closed: a small shadow under the pointer.
        pose.shadowOpacity = isOpen ? 0.85 : isHovering ? 0.7 : 0
        pose.shadowRadius = isOpen ? OpenPlayer.shadowRadius : 6
        pose.opacity = islandHidden ? 0 : 1
        pose.player = isOpen ? 1 : 0
        pose.cover = isOpen || vm.showsClosedPlayer ? 1 : 0
        return pose
    }

    /// A swipe in progress shrinks or grows the notch a little.
    private var gestureScale: CGFloat {
        guard gestureProgress != 0 else { return 1.0 }
        return max(0.6, 1.0 + gestureProgress * 0.01)
    }

    var body: some View {
        let geometry = self.geometry
        let pose = self.pose(geometry)
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                NotchStage(
                    pose: pose, geometry: geometry,
                    showsPlayer: isOpen && !coordinator.firstLaunch,
                    showsCover: vm.showsClosedPlayer || (isOpen && !coordinator.firstLaunch),
                    waveformRests: closedWaveformStillUntilHovered && !isHovering && !isOpen,
                    closedPlayerFadingOut: vm.closedPlayerFadingOut,
                    playerHeight: $playerHeight)
                    .animation(NotchMotion.animation, value: pose)
                    .opacity(1 - min(abs(gestureProgress) * 0.01, 0.2))
                    // The pointer's area is where the notch is going, not where it is. It takes in
                    // the gap above the island, so pushing the pointer to the top of the screen
                    // still reaches it, and a strip while the notch is hidden for full screen.
                    .frame(
                        width: pose.width,
                        height: pose.topGap + (pose.height > 0 ? pose.height : 10),
                        alignment: .top)
                    // macOS sends clicks on fully clear pixels to whatever is behind, but not
                    // hovering: the gap above the island and the notch's top corners lit up
                    // under the pointer and then ignored the click. This is just enough to catch it.
                    .background(Color.black.opacity(!isOpen && pose.height > 0 && !islandHidden ? 0.01 : 0))
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        handleHover(hovering)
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
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in pressBegan() }
                            .onEnded { press in
                                pressEnded(at: press.location, in: CGSize(width: pose.width, height: pose.topGap + pose.height))
                            }
                    )
                    .onAppear { vm.musicChanged(hasMusic) }
                    .onChange(of: hasMusic) { _, playing in vm.musicChanged(playing) }
                    .onChange(of: vm.notchState) { _, newState in
                        if newState == .closed { isHovering = false }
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
        .animation(Self.swipeSpring, value: gestureProgress)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
    }
}

#Preview {
    let vm = NotchViewModel()
    vm.open()
    return NotchView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}
