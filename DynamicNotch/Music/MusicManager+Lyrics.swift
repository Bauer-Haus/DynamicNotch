//
//  MusicManager+Lyrics.swift
//  DynamicNotch
//
//  Lyrics for the current song: time-synced from the web when there are some, otherwise
//  Apple Music's own; and the line being sung now.
//

import Defaults
import SwiftUI

extension MusicManager {
    func fetchLyricsIfAvailable(bundleIdentifier: String?, title: String, artist: String, duration: Double, force: Bool = false) {
        guard Defaults[.enableLyrics], !title.isEmpty else {
            lyricsTask?.cancel()
            lyricsKey = nil
            DispatchQueue.main.async {
                self.isFetchingLyrics = false
                self.currentLyrics = ""
                self.syncedLyrics = []
            }
            return
        }

        let key = title + "\u{1F}" + artist
        guard force || key != lyricsKey else { return }
        lyricsKey = key
        lyricsTask?.cancel()

        lyricsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.isFetchingLyrics = true
            self.currentLyrics = ""
            self.syncedLyrics = []

            // Time-synced lyrics show the line being sung, so they win. Apple Music's own
            // lyrics have no timing and are only used when the web has no synced version.
            let web = await Lyrics.web(title: title, artist: artist, duration: duration)
            var plain = web.plain
            if web.synced.isEmpty, bundleIdentifier?.contains(PlayerScript.musicBundleID) == true,
               PlayerScript.isRunning(PlayerScript.musicBundleID) {
                let native = await Lyrics.fromAppleMusic()
                if !native.isEmpty { plain = native }
            }

            // A newer track may have started while we were waiting.
            guard !Task.isCancelled, self.lyricsKey == key else { return }
            self.syncedLyrics = web.synced
            self.currentLyrics = plain
            self.isFetchingLyrics = false
        }
    }

    func lyricLine(at elapsed: Double) -> String {
        guard !syncedLyrics.isEmpty else { return currentLyrics }
        return Lyrics.line(in: syncedLyrics, at: elapsed)
    }
}
