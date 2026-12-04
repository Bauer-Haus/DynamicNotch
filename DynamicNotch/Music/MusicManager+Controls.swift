//
//  MusicManager+Controls.swift
//  DynamicNotch
//
//  The player's buttons, and instant feedback: a press changes the notch at once, and the
//  player's own report follows 30-250 ms later. Until it confirms (or `optimisticHold`
//  passes), reports that still show the old value are stale and ignored, so the button
//  doesn't flick back.
//

import SwiftUI

/// A value the notch shows straight after a button press, until the player confirms it.
struct PendingValue<T: Equatable>: Equatable {
    var value: T
    var until: Date
}

extension MusicManager {
    // MARK: - Reconciling reports with presses

    /// What to show for a value the player just reported, given a recent button press.
    nonisolated static func reconcile<T: Equatable>(
        reported: T, pending: PendingValue<T>?, now: Date
    ) -> (shown: T, pending: PendingValue<T>?) {
        guard let pending, now < pending.until else { return (reported, nil) }
        if reported == pending.value { return (reported, nil) }   // confirmed
        return (pending.value, pending)                           // stale report
    }

    /// Repeat after one press: Spotify only has off and all; the others cycle off, all, one.
    nonisolated static func nextRepeatMode(after mode: RepeatMode, offAndAllOnly: Bool) -> RepeatMode {
        if offAndAllOnly { return mode == .off ? .all : .off }
        switch mode {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    /// The report with any value a recent press changed kept as pressed until confirmed.
    func applyPendingPresses(to reported: PlaybackState, now: Date) -> PlaybackState {
        var state = reported
        func settle<T: Equatable>(_ value: inout T, _ pending: inout PendingValue<T>?) {
            let result = Self.reconcile(reported: value, pending: pending, now: now)
            value = result.shown
            pending = result.pending
        }
        settle(&state.isPlaying, &pendingPlaying)
        settle(&state.isShuffled, &pendingShuffle)
        settle(&state.repeatMode, &pendingRepeat)
        settle(&state.isFavorite, &pendingFavorite)
        let volume = Self.reconcile(reported: Int((state.volume * 100).rounded()), pending: pendingVolume, now: now)
        if volume.pending != nil { state.volume = self.volume }
        pendingVolume = volume.pending
        return state
    }

    /// Keeps a just-shown skip or seek position over older reports that disagree.
    func applyPendingPosition(to state: inout PlaybackState, now: Date) {
        guard let pending = pendingPosition else { return }
        if now >= pending.until {
            pendingPosition = nil
            return
        }
        let playing = state.isPlaying
        let expected = pending.position + (playing ? now.timeIntervalSince(pending.at) : 0)
        let reported = state.currentTime + (playing ? now.timeIntervalSince(state.lastUpdated) : 0)
        if abs(reported - expected) < 1.5 {
            pendingPosition = nil   // confirmed
        } else {
            state.currentTime = pending.position   // an older report
            state.lastUpdated = pending.at
        }
    }

    /// A press is shown until `optimisticHold` from now.
    private func pending<T: Equatable>(_ value: T) -> PendingValue<T> {
        PendingValue(value: value, until: Date().addingTimeInterval(Self.optimisticHold))
    }

    private func scheduleConfirmationCheck() {
        confirmationCheck?.cancel()
        confirmationCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.optimisticHold + 0.1))
            guard let self, !Task.isCancelled else { return }
            self.forceUpdate()
            if let last = self.lastReportedState { self.updateFromPlaybackState(last) }
        }
    }

    // MARK: - Play and pause

    func play() {
        showPlaying(true)
        Task { await activeController?.play() }
    }

    func pause() {
        showPlaying(false)
        Task { await activeController?.pause() }
    }

    func togglePlay() {
        showPlaying(!isPlaying)
        Task { await activeController?.togglePlay() }
    }

    /// Flips play/pause in the notch at once, freezing or restarting the progress bar from
    /// where it is now.
    private func showPlaying(_ playing: Bool) {
        guard activeController != nil else { return }
        let now = Date()
        elapsedTime = estimatedPlaybackPosition(at: now)
        timestampDate = now
        pendingPlaying = PendingValue(value: playing, until: now.addingTimeInterval(Self.optimisticHold))
        scheduleConfirmationCheck()
        guard playing != isPlaying else { return }
        setPlayingShown(playing)
    }

    // MARK: - Shuffle, repeat, favourite

    func toggleShuffle() {
        guard activeController != nil else { return }
        isShuffled.toggle()
        pendingShuffle = pending(isShuffled)
        scheduleConfirmationCheck()
        Task { await activeController?.toggleShuffle() }
    }

    func toggleRepeat() {
        guard let controller = activeController else { return }
        repeatMode = Self.nextRepeatMode(after: repeatMode, offAndAllOnly: controller is SpotifyController)
        pendingRepeat = pending(repeatMode)
        scheduleConfirmationCheck()
        Task { await controller.toggleRepeat() }
    }

    func toggleFavoriteTrack() {
        guard canFavoriteTrack else { return }
        setFavorite(!isFavoriteTrack)
    }

    func setFavorite(_ favorite: Bool) {
        guard canFavoriteTrack, let controller = activeController else { return }
        isFavoriteTrack = favorite
        pendingFavorite = pending(favorite)
        scheduleConfirmationCheck()
        Task { @MainActor in
            await controller.setFavorite(favorite)
            try? await Task.sleep(for: .milliseconds(150))
            await controller.updatePlaybackInfo()
        }
    }

    // MARK: - Position

    /// Next and previous both land at the start of a song (previous restarts this one if it's
    /// a few seconds in), so the times jump there at once. Then ask for the real state: Music
    /// sends no update when it restarts a song, so the bar kept counting from the old time.
    func nextTrack() {
        showPosition(0)
        Task {
            await activeController?.nextTrack()
            await activeController?.updatePlaybackInfo()
        }
    }

    func previousTrack() {
        showPosition(0)
        Task {
            await activeController?.previousTrack()
            await activeController?.updatePlaybackInfo()
        }
    }

    func seek(to position: TimeInterval) {
        showPosition(position)
        Task { await activeController?.seek(to: position) }
    }

    func skip(seconds: TimeInterval) {
        let newPos = min(max(0, estimatedPlaybackPosition() + seconds), songDuration)
        seek(to: newPos)
    }

    /// Moves the progress bar and times to `position` now, ahead of the player's confirmation.
    private func showPosition(_ position: TimeInterval) {
        guard activeController != nil else { return }
        let now = Date()
        elapsedTime = max(0, position)
        timestampDate = now
        pendingPosition = (elapsedTime, now, now.addingTimeInterval(Self.positionHold))
    }

    // MARK: - Volume

    /// Shows the new volume at once and sends only the latest level: while the slider is
    /// dragged, levels that a newer one replaced before being sent are skipped.
    func setVolume(to level: Double) {
        guard let controller = activeController else { return }
        let clamped = max(0, min(1, level))
        volume = clamped
        pendingVolume = pending(PlayerScript.volumePercent(clamped))
        scheduleConfirmationCheck()
        volumeTarget = clamped
        guard !volumeSending else { return }
        volumeSending = true
        Task { @MainActor in
            while let target = self.volumeTarget {
                self.volumeTarget = nil
                await controller.setVolume(target)
            }
            self.volumeSending = false
        }
    }
}
