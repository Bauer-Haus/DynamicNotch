//
//  AlbumArtView.swift
//  DynamicNotch
//
//  The album cover, closed and open; clicking it in the open player opens the music app.
//

import AVKit
import SwiftUI

struct AlbumArtView: View {
    @ObservedObject var musicManager = MusicManager.shared
    /// 0 in the closed notch ... 1 in the open player, where pausing shrinks and dims it.
    var openness: CGFloat = 1

    var body: some View {
        albumArtButton
    }

    /// Pausing shrinks the cover to 80% and dims it to half brightness, playing brings it
    /// back, on one spring with a slight overshoot: all fitted to an iPhone screen recording
    /// (to within ~1 px of its size, frame by frame).
    static let pausedScale: CGFloat = 0.8
    static let pausedDim: Double = 0.5
    static let playPauseSpring = Animation.spring(response: 0.38, dampingFraction: 0.7)

    private var albumArtButton: some View {
        Button {
            musicManager.openMusicApp()
        } label: {
            albumArtImage
        }
        .buttonStyle(PlainButtonStyle())
        .padding(musicManager.isPlaying ? 0 : MusicPlayerImageSizes.size.opened.width * (1 - Self.pausedScale) / 2 * openness)
        .animation(Self.playPauseSpring, value: musicManager.isPlaying)
    }

    private var albumArtImage: some View {
        Image(nsImage: musicManager.displayedAlbumArt)
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .overlay(Color.black.opacity(musicManager.isPlaying ? 0 : Self.pausedDim * openness))
            .clipped()
            .clipShape(
                AlbumArtShape()
            )
    }
}
