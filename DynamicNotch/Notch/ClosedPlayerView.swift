//
//  ClosedPlayerView.swift
//  DynamicNotch
//
//  The closed notch's player: the cover on the left, the waveform on the right, either side
//  of the camera (or inside the island's pill).
//

import Defaults
import SwiftUI

struct ClosedPlayerView: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var musicManager = MusicManager.shared
    @Default(.closedWaveformStillUntilHovered) var closedWaveformStillUntilHovered

    let geometry: NotchGeometry
    let namespace: Namespace.ID
    let isHovering: Bool
    let gestureProgress: CGFloat

    /// The closed cover's and waveform's link to the open player's, cut while they grow out
    /// of the bare notch after a close.
    private func closedID(_ id: String) -> String {
        vm.closedPlayerGrowing ? id + ".growing" : id
    }

    var body: some View {
        HStack(spacing: geometry.isIsland ? NotchGeometry.closedPlayerSpacing : nil) {
            Image(nsImage: musicManager.displayedAlbumArt)
                .resizable()
                .clipped()
                .clipShape(AlbumArtShape())
                .matchedGeometryEffect(id: closedID("albumArt"), in: namespace)
                .frame(width: geometry.closedArtSize, height: geometry.closedArtSize)
                .padding(.leading, geometry.closedArtLeading)

            // Clear, not black: the notch is already black here, and a black fill sat on top
            // of the cover's corner while it shrank in from the open player.
            Color.clear
                .frame(width: geometry.closedPlayerMiddleWidth)

            HStack {
                // Like the iPhone: the bars are windows onto blurred album art. Optionally, like
                // Apple's MacBook island, they hold still until the pointer is over the notch.
                AlbumWaveform(width: geometry.waveformWidth, height: geometry.waveformHeight,
                              isResting: closedWaveformStillUntilHovered && !isHovering,
                              fillsWidth: geometry.isIsland)
                    .matchedGeometryEffect(id: closedID("spectrum"), in: namespace)
                    .frame(width: geometry.waveformWidth, height: geometry.waveformHeight)
            }
            .frame(
                width: max(0, geometry.waveformWidth + gestureProgress / 2),
                height: geometry.closedArtSize,
                alignment: .center
            )
            .padding(.trailing, geometry.closedWaveformTrailing)
        }
        .frame(height: geometry.closedPlayerHeight, alignment: .center)
    }
}
