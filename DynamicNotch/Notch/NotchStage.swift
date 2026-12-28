//
//  NotchStage.swift
//  DynamicNotch
//
//  Draws the notch for one instant of its motion. SwiftUI calls this every frame with the pose
//  in between, and everything on screen is worked out from that: nothing in here has an
//  animation, a transition or a timer of its own.
//

import SwiftUI

struct NotchStage: View, Animatable {
    /// Where the notch is now (in between, while it moves).
    var pose: NotchPose
    /// Sizes that don't move: the closed player's places and the open player's.
    let geometry: NotchGeometry
    /// The number of the cover's current or latest trip from closed to open.
    let trip: Int
    /// The cover and waveform sit in their open places: open, or closing to the bare notch.
    let coverIsOpen: Bool
    let showsPlayer: Bool
    let showsCover: Bool
    let waveformRests: Bool
    /// The closed player leaving because the music stopped.
    let closedPlayerFadingOut: Bool
    @Binding var playerHeight: CGFloat

    @EnvironmentObject private var vm: NotchViewModel

    var animatableData: NotchPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        let outline = NotchOutline(pose: pose, island: geometry.isIsland)
        ZStack(alignment: .top) {
            outline
                .fill(.black)
                .shadow(color: .black.opacity(min(max(pose.shadowOpacity, 0), 1)), radius: max(pose.shadowRadius, 0))
                .allowsHitTesting(false)

            // Seals the notch to the top edge; the island doesn't touch it.
            if !geometry.isIsland {
                Rectangle()
                    .fill(.black)
                    .frame(width: max(0, pose.width - 2 * pose.topRadius), height: 1)
                    .allowsHitTesting(false)
            }

            contents
                .clipShape(outline)
        }
        .frame(width: windowSize.width, height: windowSize.height, alignment: .top)
        .opacity(min(max(pose.opacity, 0), 1))
    }

    private var contents: some View {
        ZStack(alignment: .top) {
            // Stays laid out at its open size however small the notch is; the outline covers it.
            if showsPlayer || pose.player > 0.001 {
                MusicPlayerView()
                    .frame(width: geometry.openContentWidth)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { playerHeight = $0.rounded() }
                    .padding(.top, geometry.openTopInset)
                    .animation(nil) { player in
                        player
                            .blur(radius: 30 * max(0, 1 - pose.player))
                            .scaleEffect(geometry.openScale(pose), anchor: .top)
                            .opacity(NotchPose.opacity(pose.player))
                    }
                    .allowsHitTesting(geometry.isOpen)
                    .transition(.identity)
            }

            // One cover and one waveform, open and closed: they move, rather than hand over.
            if showsCover || pose.cover > 0.001 {
                let progress = coverIsOpen ? pose.progress(ofTrip: trip) : 0
                let size = MusicPlayerImageSizes.size.opened
                AlbumArtView(openness: progress)
                    .frame(width: size.width, height: size.height)
                    .modifier(LeavesWithTheMusic(leaving: closedPlayerFadingOut && !coverIsOpen))
                    .animation(nil) { cover in
                        cover.modifier(Placed(in: geometry.coverFrame(progress, pose: pose), from: size, cover: pose.cover))
                    }
                    .allowsHitTesting(geometry.isOpen)
                    .transition(.identity)

                let frame = geometry.waveformFrame(progress, pose: pose)
                AlbumWaveform(width: frame.width, height: frame.height,
                              isResting: waveformRests, fillsWidth: geometry.isIsland)
                    .modifier(OpensVisualizer(vm: vm))
                    .modifier(LeavesWithTheMusic(leaving: closedPlayerFadingOut && !coverIsOpen))
                    .animation(nil) { bars in
                        bars
                            .frame(width: frame.width, height: frame.height)
                            // In a box that never changes size, so layout has nothing to animate.
                            .frame(width: size.width, height: size.height)
                            .modifier(Placed(in: frame, from: frame.size, cover: pose.cover))
                    }
                    .allowsHitTesting(geometry.isOpen)
                    .transition(.identity)
            }
        }
        .frame(width: windowSize.width, height: windowSize.height, alignment: .top)
        .offset(y: pose.topGap)
    }
}

/// The notch's outline for one pose, centred at the top of the window. Its size comes from the
/// pose and not from layout, which would round it to whole pixels.
private struct NotchOutline: Shape {
    let pose: NotchPose
    let island: Bool

    func path(in rect: CGRect) -> Path {
        let width = max(pose.width, 0), height = max(pose.height, 0)
        return NotchShape(topCornerRadius: pose.topRadius, bottomCornerRadius: pose.bottomRadius, island: island)
            .path(in: CGRect(x: rect.midX - width / 2, y: rect.minY + pose.topGap, width: width, height: height))
    }
}

/// Puts a view into `frame` (measured from the top centre of the notch), and brings it out of
/// the bare notch: small, soft and clear at 0, itself at 1. The view is centred in a box the
/// size of the open cover at the top of the notch, and `from` is its own size there.
private struct Placed: ViewModifier {
    let frame: CGRect
    let from: CGSize
    let cover: CGFloat

    init(in frame: CGRect, from: CGSize, cover: CGFloat) {
        self.frame = frame
        self.from = from
        self.cover = cover
    }

    func body(content: Content) -> some View {
        content
            .blur(radius: 10 * max(0, 1 - cover))
            .opacity(NotchPose.opacity(cover))
            .modifier(Move(
                scale: from.width > 0 ? frame.width / from.width * (0.8 + 0.2 * cover) : 0,
                centre: CGPoint(x: frame.midX, y: frame.midY)))
    }

    /// Has no animatable data, so SwiftUI can't animate it: after a close the cover changes
    /// from its open place to its closed one while it's clear, and must not be seen to travel.
    private struct Move: GeometryEffect {
        let scale: CGFloat
        let centre: CGPoint

        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(
                CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)
                    .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                    .concatenating(CGAffineTransform(translationX: size.width / 2 + centre.x, y: centre.y)))
        }
    }
}

/// When the music stops the closed cover and waveform shrink and fade first, in place, and only
/// then does the pill close (`NotchViewModel.musicChanged`).
private struct LeavesWithTheMusic: ViewModifier {
    let leaving: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(leaving ? 0.6 : 1)
            .opacity(leaving ? 0 : 1)
    }
}
