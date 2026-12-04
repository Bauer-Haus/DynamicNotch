//
//  MusicManager+Artwork.swift
//  DynamicNotch
//
//  The cover: noticing a new song or new art, decoding it off the main thread, falling back
//  to the app's icon if none arrives, and the blurred backdrop for the visualizer.
//

import SwiftUI

extension MusicManager {
    /// On a new song or new artwork: update the cover and fetch lyrics.
    func updateArtworkAndLyrics(for state: PlaybackState) {
        let titleChanged = state.title != lastArtworkTitle
        let artistChanged = state.artist != lastArtworkArtist
        let albumChanged = state.album != lastArtworkAlbum
        let bundleChanged = state.bundleIdentifier != lastArtworkBundleIdentifier
        let artworkChanged = state.artwork != nil && state.artwork != artworkData
        let hasContentChange = titleChanged || artistChanged || albumChanged || artworkChanged || bundleChanged

        ArtworkLog.log.debug("Manager title=\(state.title, privacy: .public) art=\(ArtworkLog.id(state.artwork), privacy: .public) had=\(ArtworkLog.id(self.artworkData), privacy: .public) changed=\(hasContentChange) artChanged=\(artworkChanged)")
        guard hasContentChange else { return }

        if artworkChanged, let artwork = state.artwork {
            appIconFallback?.cancel()
            updateArtwork(artwork)
        } else if state.artwork == nil {
            // A new track's artwork often arrives a moment after its title (stations take
            // ~0.1-0.5 s). Keep the current art briefly; use the app icon only if none comes.
            appIconFallback?.cancel()
            let bundleID = state.bundleIdentifier
            appIconFallback = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Self.artworkWait))
                guard let self, !Task.isCancelled, self.artworkData == nil,
                      let appIconImage = AppIconAsNSImage(for: bundleID) else { return }
                ArtworkLog.log.debug("No cover after \(Self.artworkWait) s: app icon")
                self.updateAlbumArt(newAlbumArt: appIconImage)
            }
        }
        artworkData = state.artwork

        if artworkChanged || state.artwork == nil {
            lastArtworkTitle = state.title
            lastArtworkArtist = state.artist
            lastArtworkAlbum = state.album
            lastArtworkBundleIdentifier = state.bundleIdentifier
        }

        fetchLyricsIfAvailable(bundleIdentifier: state.bundleIdentifier, title: state.title, artist: state.artist, duration: state.duration)
    }

    private func updateArtwork(_ artworkData: Data) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            // Album art is drawn well under 256 pt even in the open notch; a 512 px copy is plenty.
            let decoded = NSImage.thumbnail(from: artworkData, maxPixelSize: 512) ?? NSImage(data: artworkData)
            ArtworkLog.log.debug("Decoded \(ArtworkLog.id(artworkData), privacy: .public): \(decoded == nil ? "failed" : "ok", privacy: .public)")
            if let artworkImage = decoded {
                DispatchQueue.main.async { [weak self] in
                    self?.updateAlbumArt(newAlbumArt: artworkImage)
                }
            }
        }
    }

    func updateAlbumArt(newAlbumArt: NSImage) {
        let displayed = newAlbumArt.withRaisedBlackLevel()  // ~1 ms for a 512 px cover
        withAnimation(.smooth) {
            self.albumArt = newAlbumArt
            self.displayedAlbumArt = displayed
        }
        newAlbumArt.visualizerBackdrop { [weak self] image in
            guard let self, self.albumArt === newAlbumArt else { return }
            withAnimation(.smooth) {
                self.visualizerBackdrop = image
            }
        }
    }
}
