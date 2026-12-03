//
//  SettingsKeys.swift
//  DynamicNotch
//
//  Every saved setting (its key and default) and the setting types.
//

import SwiftUI
import Defaults

let bundleIdentifier = Bundle.main.bundleIdentifier!
let spacing: CGFloat = 16

enum HideNotchOption: String, Defaults.Serializable {
    case always
    case nowPlayingOnly
    case never
}

// Define notification names at file scope
extension Notification.Name {
    static let mediaControllerChanged = Notification.Name("mediaControllerChanged")
}

// Media controller types for selection in settings
enum MediaControllerType: String, CaseIterable, Identifiable, Defaults.Serializable {
    case nowPlaying = "Now Playing"
    case appleMusic = "Apple Music"
    case spotify = "Spotify"
    
    var id: String { self.rawValue }

    /// The sources offered in onboarding and Settings: Now Playing is left out if this
    /// macOS version blocks it.
    @MainActor static var available: [MediaControllerType] {
        MusicManager.shared.isNowPlayingDeprecated ? allCases.filter { $0 != .nowPlaying } : allCases
    }
}

extension Defaults.Keys {
    // MARK: General
    static let menubarIcon = Key<Bool>("menubarIcon", default: true)
    static let showOnAllDisplays = Key<Bool>("showOnAllDisplays", default: false)
    static let automaticallySwitchDisplay = Key<Bool>("automaticallySwitchDisplay", default: true)
    
    // MARK: Behavior
    static let minimumHoverDuration = Key<TimeInterval>("minimumHoverDuration", default: 0.3)
    static let enableHaptics = Key<Bool>("enableHaptics", default: true)
    static let openNotchOnHover = Key<Bool>("openNotchOnHover", default: true)
    static let notchHeightMode = Key<WindowHeightMode>(
        "notchHeightMode",
        default: WindowHeightMode.matchRealNotchSize
    )
    static let nonNotchHeightMode = Key<WindowHeightMode>(
        "nonNotchHeightMode",
        default: WindowHeightMode.matchMenuBar
    )
    static let nonNotchHeight = Key<CGFloat>("nonNotchHeight", default: 32)
    static let notchHeight = Key<CGFloat>("notchHeight", default: 32)
    static let showOnLockScreen = Key<Bool>("showOnLockScreen", default: false)
    static let hideFromScreenRecording = Key<Bool>("hideFromScreenRecording", default: false)
    
    // MARK: Appearance
    /// Black rounded corners at the bottom of the screen, matching its top ones.
    static let roundBottomScreenCorners = Key<Bool>("roundBottomScreenCorners", default: true)
    /// Apple's island size, or a wider fixed size to suit the MacBook notch.
    static let openNotchWidth = Key<OpenNotchWidth>("openNotchWidth", default: .matchNotch)
    /// Displays without a notch (external displays): a notch hanging from the top edge, or a
    /// floating island like Apple's PROLED MacBook.
    static let externalDisplayStyle = Key<ExternalDisplayStyle>("externalDisplayStyle", default: .island)
    /// The island leaves the screen while nothing is playing (an external display has no
    /// camera for an empty pill to hide).
    static let islandHidesWhenIdle = Key<Bool>("islandHidesWhenIdle", default: true)
    
    // MARK: Gestures
    static let enableGestures = Key<Bool>("enableGestures", default: true)
    static let closeGestureEnabled = Key<Bool>("closeGestureEnabled", default: true)
    static let mediaSwipeGestures = Key<Bool>("mediaSwipeGestures", default: false)
    static let gestureSensitivity = Key<CGFloat>("gestureSensitivity", default: 200.0)
    
    // MARK: Media playback
    /// The closed notch's waveform holds still until the pointer is over it, like Apple's
    /// MacBook island. Off: it always follows the music.
    static let closedWaveformStillUntilHovered = Key<Bool>("closedWaveformStillUntilHovered", default: false)
    static let waitInterval = Key<Double>("waitInterval", default: 10) // matches apple's wait time on iPhone
    static let enableLyrics = Key<Bool>("enableLyrics", default: false)
    static let musicControlSlots = Key<[MusicControlButton]>(
        "musicControlSlots",
        default: MusicControlButton.defaultLayout
    )
    
    // MARK: Visualizer
    /// Whether the full-screen visualizer shows the cover.
    static let visualizerShowsArtwork = Key<Bool>("visualizerShowsArtwork", default: true)
    /// Its speaker pulses (`SpeakerLayout` raw value: off, 2.0, 2.1, 5.1).
    static let visualizerSpeakers = Key<Int>("visualizerSpeakers", default: 1)
    /// Holds the visualizer back to match Bluetooth headphones (AirPods play the sound later
    /// than the tap sees it), by `visualizerAirPodsDelayMs`.
    static let visualizerAirPodsDelay = Key<Bool>("visualizerAirPodsDelay", default: false)
    static let visualizerAirPodsDelayMs = Key<Int>("visualizerAirPodsDelayMs", default: 150)

    // MARK: Fullscreen Media Detection
    static let hideNotchOption = Key<HideNotchOption>("hideNotchOption", default: .nowPlayingOnly)
    
    // MARK: Media Controller
    // Now Playing works with every app. If macOS ever blocks it, MusicManager falls back to
    // Apple Music by itself (see setActiveControllerBasedOnPreference).
    static let mediaController = Key<MediaControllerType>("mediaController", default: .nowPlaying)
    
    // MARK: Housekeeping
    static let didClearLegacyURLCacheV1 = Key<Bool>("didClearLegacyURLCache_v1", default: false)
}
