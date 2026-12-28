//
//  MusicPlayerView.swift
//  DynamicNotch
//
//  The open notch's player layout: title on top, then the progress bar and controls. The
//  cover and waveform either side of the title are drawn by NotchStage, as they're also the
//  closed notch's; this leaves room for them.
//

import AVKit
import SwiftUI

struct MusicPlayerView: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        // Laid out like Apple's Dynamic Island: cover, song and live waveform on top, a
        // full-width progress bar, then a full-width row of controls (sizes: `OpenPlayer`).
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                Color.clear.frame(width: OpenPlayer.artSize)
                SongInfoView()
                    .padding(.leading, OpenPlayer.artToText)
                    .drawingGroup()
                    .compositingGroup()
                Color.clear.frame(width: OpenPlayer.waveformSide(closedHeight: vm.closedNotchSize.height))
                    .padding(.leading, 8)
            }
            .frame(height: MusicPlayerImageSizes.size.opened.height)

            PlaybackProgressView()
                .padding(.top, OpenPlayer.progressTop)

            MusicControlsView()
                .padding(.top, OpenPlayer.controlsTop)
        }
    }
}

/// Clicking the open player's waveform opens the full-screen visualizer; it grows a little
/// under the pointer to show it can be clicked.
struct OpensVisualizer: ViewModifier {
    let vm: NotchViewModel
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && vm.notchState == .open ? 1.15 : 1)
            .contentShape(Rectangle().inset(by: -6))
            .onHover { h in withAnimation(.smooth(duration: 0.2)) { hovering = h } }
            .onTapGesture { vm.openVisualizer() }
            .help("Open Visualizer")
    }
}
