//
//  MusicManager.swift
//  DynamicNotch
//
//  The now-playing hub: the current song, artwork, playback state and lyrics, from
//  whichever music source is chosen. Buttons go through here.
//
//  Split by concern:
//    MusicManager.swift           state, choosing the source, taking in its reports
//    MusicManager+Controls.swift  buttons, and showing their result before the player confirms
//    MusicManager+Artwork.swift   the cover: decoding, the app-icon fallback, the backdrop
//    MusicManager+Lyrics.swift    fetching lyrics and the line being sung
//

import Combine
import Defaults
import SwiftUI

let defaultImage: NSImage = .init(
    systemSymbolName: "heart.fill",
    accessibilityDescription: "Album Art"
)!

@MainActor
class MusicManager: ObservableObject {
    // MARK: - Properties
    static let shared = MusicManager()
    private var cancellables = Set<AnyCancellable>()
    private var controllerCancellables = Set<AnyCancellable>()
    private var debounceIdleTask: Task<Void, Never>?

    // Helper to check if macOS has removed support for NowPlayingController
    public private(set) var isNowPlayingDeprecated: Bool = false
    private let mediaChecker = MediaChecker()

    /// The music source in use. Read by the other MusicManager files.
    private(set) var activeController: (any MediaControllerProtocol)?

    // Published properties for UI
    @Published var songTitle: String = "I'm Handsome"
    @Published var artistName: String = "Me"
    @Published var albumArt: NSImage = defaultImage
    /// The cover as shown in the notch: blacks raised to dark grey, like the iPhone.
    @Published var displayedAlbumArt: NSImage = defaultImage.withRaisedBlackLevel()
    @Published var isPlaying = false
    @Published var album: String = "Self Love"
    @Published var isPlayerIdle: Bool = true
    @Published var animations: NotchAnimations = .init()
    /// Blurred album art the visualizer bars show through (nil until the first art loads).
    @Published var visualizerBackdrop: NSImage?
    @Published var bundleIdentifier: String? = nil
    @Published var songDuration: TimeInterval = 0
    @Published var elapsedTime: TimeInterval = 0
    @Published var timestampDate: Date = .init()
    @Published var playbackRate: Double = 1
    @Published var isShuffled: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var volume: Double = 0.5
    @Published var volumeControlSupported: Bool = true
    @Published var currentLyrics: String = ""
    @Published var isFetchingLyrics: Bool = false
    @Published var syncedLyrics: [(time: Double, text: String)] = []
    @Published var canFavoriteTrack: Bool = false
    @Published var isFavoriteTrack: Bool = false

    // MARK: Shared with the other MusicManager files
    // (Swift extensions can't add stored properties, so these can't be private.)

    // Artwork
    var artworkData: Data? = nil
    /// Shows the app icon if a new track's artwork doesn't arrive within `artworkWait`.
    var appIconFallback: Task<Void, Never>?
    nonisolated static let artworkWait: TimeInterval = 1.5
    /// The song the current artwork belongs to.
    var lastArtworkTitle: String = "I'm Handsome"
    var lastArtworkArtist: String = "Me"
    var lastArtworkAlbum: String = "Self Love"
    var lastArtworkBundleIdentifier: String? = nil

    // Instant feedback: see MusicManager+Controls.
    nonisolated static let optimisticHold: TimeInterval = 1.5
    var pendingPlaying: PendingValue<Bool>?
    var pendingShuffle: PendingValue<Bool>?
    var pendingRepeat: PendingValue<RepeatMode>?
    var pendingFavorite: PendingValue<Bool>?
    var pendingVolume: PendingValue<Int>?
    /// The player's last report, and a check that falls back to it if a press is never
    /// confirmed (player not running, command ignored).
    var lastReportedState: PlaybackState?
    var confirmationCheck: Task<Void, Never>?
    /// A position just shown for a skip or seek: older reports that disagree are ignored until
    /// the player confirms it or `until` passes. (Re-applying the last report to confirm a
    /// play press used to put the bar back on the old time for ~1 s.)
    var pendingPosition: (position: TimeInterval, at: Date, until: Date)?
    static let positionHold: TimeInterval = 2.5
    /// Latest volume waiting to be sent; only the newest matters while dragging.
    var volumeTarget: Double?
    var volumeSending = false

    // Lyrics
    var lyricsTask: Task<Void, Never>?
    /// Title + artist the current lyrics belong to, so artwork-only updates don't refetch.
    var lyricsKey: String?

    // MARK: - Initialization
    init() {
        // A new music source in Settings or onboarding takes over straight away.
        Defaults.publisher(.mediaController, options: [])
            .removeDuplicates { $0.newValue == $1.newValue }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.setActiveControllerBasedOnPreference()
            }
            .store(in: &cancellables)

        // Turning lyrics on fetches them for the song that's already playing.
        Defaults.publisher(.enableLyrics, options: [])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Before anything has played the title is a placeholder, not a real song.
                guard let self, self.bundleIdentifier != nil else { return }
                self.fetchLyricsIfAvailable(bundleIdentifier: self.bundleIdentifier, title: self.songTitle, artist: self.artistName, duration: self.songDuration, force: true)
            }
            .store(in: &cancellables)

        // Initialize deprecation check asynchronously
        Task { @MainActor in
            do {
                self.isNowPlayingDeprecated = try await self.mediaChecker.checkDeprecationStatus()
                print("Deprecation check completed: \(self.isNowPlayingDeprecated)")
            } catch {
                print("Failed to check deprecation status: \(error). Defaulting to false.")
                self.isNowPlayingDeprecated = false
            }
            
            // Initialize the active controller after deprecation check
            self.setActiveControllerBasedOnPreference()
        }
    }

    // No deinit: `shared` lives as long as the app, and its subscriptions cancel themselves
    // if it is ever released. `destroy()` is for tearing down explicitly.
    public func destroy() {
        debounceIdleTask?.cancel()
        lyricsTask?.cancel()
        appIconFallback?.cancel()
        confirmationCheck?.cancel()
        cancellables.removeAll()
        controllerCancellables.removeAll()
        activeController = nil
    }

    // MARK: - Choosing the source
    private func createController(for type: MediaControllerType) -> (any MediaControllerProtocol)? {
        // Cleanup previous controller
        if activeController != nil {
            controllerCancellables.removeAll()
            activeController = nil
        }

        let newController: (any MediaControllerProtocol)?

        switch type {
        case .nowPlaying:
            // Only create NowPlayingController if not deprecated on this macOS version
            if !self.isNowPlayingDeprecated {
                newController = NowPlayingController()
            } else {
                return nil
            }
        case .appleMusic:
            newController = AppleMusicController()
        case .spotify:
            newController = SpotifyController()
        }

        // Set up state observation for the new controller
        if let controller = newController {
            controller.playbackStatePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] state in
                    guard let self = self,
                          self.activeController === controller else { return }
                    self.updateFromPlaybackState(state)
                }
                .store(in: &controllerCancellables)
        }

        return newController
    }

    private func setActiveControllerBasedOnPreference() {
        let preferredType = Defaults[.mediaController]
        print("Preferred Media Controller: \(preferredType)")

        // If NowPlaying is deprecated but that's the preference, use Apple Music instead
        let controllerType = (self.isNowPlayingDeprecated && preferredType == .nowPlaying)
            ? .appleMusic
            : preferredType

        if let controller = createController(for: controllerType) {
            setActiveController(controller)
        } else if controllerType != .appleMusic, let fallbackController = createController(for: .appleMusic) {
            // Fallback to Apple Music if preferred controller couldn't be created
            setActiveController(fallbackController)
        }
    }

    private func setActiveController(_ controller: any MediaControllerProtocol) {
        activeController = controller
        canFavoriteTrack = controller.supportsFavorite
        forceUpdate()
    }

    // MARK: - Taking in the player's reports
    func updateFromPlaybackState(_ reported: PlaybackState) {
        lastReportedState = reported
        let now = Date()
        var state = applyPendingPresses(to: reported, now: now)

        if state.isPlaying != self.isPlaying {
            NSLog("Playback state changed: \(state.isPlaying ? "Playing" : "Paused")")
            withAnimation(.smooth) {
                self.isPlaying = state.isPlaying
                self.updateIdleState(state: state.isPlaying)
            }
        }

        updateArtworkAndLyrics(for: state)
        applyPendingPosition(to: &state, now: now)

        // Every published change redraws the notch, so only publish real changes.
        publishIfChanged(\.songTitle, state.title)
        publishIfChanged(\.artistName, state.artist)
        publishIfChanged(\.album, state.album)
        publishIfChanged(\.elapsedTime, state.currentTime)
        publishIfChanged(\.songDuration, state.duration)
        publishIfChanged(\.playbackRate, state.playbackRate)
        publishIfChanged(\.isShuffled, state.isShuffled)
        if state.bundleIdentifier != self.bundleIdentifier {
            self.bundleIdentifier = state.bundleIdentifier
            self.volumeControlSupported = activeController?.supportsVolumeControl ?? false
        }
        publishIfChanged(\.repeatMode, state.repeatMode)
        publishIfChanged(\.isFavoriteTrack, state.isFavorite)
        publishIfChanged(\.volume, state.volume)
        publishIfChanged(\.timestampDate, state.lastUpdated)
    }

    /// Sets a published property only if the value is new (each set redraws the notch).
    private func publishIfChanged<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<MusicManager, T>, _ value: T) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    private func updateIdleState(state: Bool) {
        if state {
            isPlayerIdle = false
            debounceIdleTask?.cancel()
        } else {
            debounceIdleTask?.cancel()
            debounceIdleTask = Task { [weak self] in
                guard let self = self else { return }
                try? await Task.sleep(for: .seconds(Defaults[.waitInterval]))
                withAnimation {
                    self.isPlayerIdle = !self.isPlaying
                }
            }
        }
    }

    /// Flips play/pause at once (for a button press), with the idle timer to match.
    func setPlayingShown(_ playing: Bool) {
        withAnimation(.smooth) {
            isPlaying = playing
            updateIdleState(state: playing)
        }
    }

    // MARK: - Playback Position Estimation
    public func estimatedPlaybackPosition(at date: Date = Date()) -> TimeInterval {
        guard isPlaying else { return min(elapsedTime, songDuration) }

        let timeDifference = date.timeIntervalSince(timestampDate)
        let estimated = elapsedTime + (timeDifference * playbackRate)
        return min(max(0, estimated), songDuration)
    }

    // MARK: - The player app
    func openMusicApp() {
        guard let bundleID = bundleIdentifier else {
            print("Error: appBundleIdentifier is nil")
            return
        }

        let workspace = NSWorkspace.shared
        if let appURL = workspace.urlForApplication(withBundleIdentifier: bundleID) {
            let configuration = NSWorkspace.OpenConfiguration()
            workspace.openApplication(at: appURL, configuration: configuration) { (app, error) in
                if let error = error {
                    print("Failed to launch app with bundle ID: \(bundleID), error: \(error)")
                } else {
                    print("Launched app with bundle ID: \(bundleID)")
                }
            }
        } else {
            print("Failed to find app with bundle ID: \(bundleID)")
        }
    }

    /// Asks the active source for its state now.
    func forceUpdate() {
        Task { [weak self] in
            if self?.activeController?.isActive() == true {
                await self?.activeController?.updatePlaybackInfo()
            }
        }
    }
    
    func syncVolumeFromActiveApp() async {
        guard let bundleID = bundleIdentifier,
              let app = PlayerScript.appName(forVolumeOf: bundleID),
              PlayerScript.isRunning(bundleID) else { return }
        let script = PlayerScript.getVolume(app: app)

        if let result = try? await AppleScriptHelper.execute(script) {
            let currentVolume = Double(result.int32Value) / 100.0
            if abs(currentVolume - self.volume) > 0.01 {
                self.volume = currentVolume
            }
        }
    }
}
