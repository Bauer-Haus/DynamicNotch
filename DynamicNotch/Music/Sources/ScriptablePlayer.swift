//
//  ScriptablePlayer.swift
//  DynamicNotch
//
//  What the AppleScript music sources (Apple Music, Spotify) share: telling the app a
//  command, refreshing after one, knowing if it's running, and hearing its own
//  "playback changed" notification.
//

import AppKit

protocol ScriptablePlayer: MediaControllerProtocol {
    /// The app's name in AppleScript (`tell application "…"`).
    static var scriptName: String { get }
    static var bundleID: String { get }
}

extension ScriptablePlayer {
    func play() async { await tell("play") }
    func pause() async { await tell("pause") }
    func togglePlay() async { await tell("playpause") }
    func nextTrack() async { await tell("next track") }

    func setVolume(_ level: Double) async {
        // The notch already shows the new level; a status query after every step of a slider
        // drag only queued up behind other commands.
        try? await AppleScriptHelper.executeVoid(PlayerScript.setVolume(level, app: Self.scriptName))
    }

    func isActive() -> Bool { PlayerScript.isRunning(Self.bundleID) }

    /// Tells the app one command.
    func tell(_ command: String) async {
        try? await AppleScriptHelper.executeVoid("tell application \"\(Self.scriptName)\" to \(command)")
    }

    /// Tells the app a command, waits `delay` for it to take, then reads its state again.
    func tellAndRefresh(_ command: String, after delay: Duration = .zero) async {
        await tell(command)
        if delay > .zero { try? await Task.sleep(for: delay) }
        await updatePlaybackInfo()
    }

    /// Refreshes each time the app posts `name` (its distributed "playback changed"
    /// notification). Cancel the task to stop.
    func refreshOnNotification(_ name: String) -> Task<Void, Never> {
        Task { @Sendable [weak self] in
            let notifications = DistributedNotificationCenter.default().notifications(
                named: NSNotification.Name(name))
            for await _ in notifications {
                await self?.updatePlaybackInfo()
            }
        }
    }
}
