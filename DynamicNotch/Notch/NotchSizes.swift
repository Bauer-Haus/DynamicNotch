//
//  NotchSizes.swift
//  DynamicNotch
//
//  Every size in the notch: Apple-measured open player dimensions and the closed notch size
//  for each screen.
//

import Defaults
import SwiftUI

let downloadSneakSize: CGSize = .init(width: 65, height: 1)

/// The open player, matched to Apple's own MacBook Dynamic Island. Measured from Apple's
/// picture of it on the same wallpaper as a screenshot of this app, scaled so the wallpaper's
/// stripes line up (1.198, matched three ways): an island 285 x 152 pt. Distances below the
/// camera are from the top of the album art, which sits just under the camera housing.
enum OpenPlayer {
    static let islandWidth: CGFloat = 285
    /// Island edge to the art, the times and the controls.
    static let sideInset: CGFloat = 16
    static let artSize: CGFloat = 50
    static let artCornerRadius: CGFloat = 10
    static let artToText: CGFloat = 9
    /// Title and artist; Apple's capitals are 10.2 pt tall.
    static let textSize: CGFloat = 13.5
    /// Title to artist, capital to capital.
    static let textLineHeight: CGFloat = 16.7
    /// The live waveform beside the title: the same size as the closed notch's, so it only moves
    /// as the notch opens and closes. Centred 25.1 pt below the art's top (level with the title).
    static let waveformCentre: CGFloat = 25.1
    /// Smallest open waveform, for a closed notch too short to show one (or hidden).
    static let minWaveformSide: CGFloat = 12

    /// The waveform's side for a closed notch this tall: as tall as the closed cover, which is
    /// the notch less 6 pt above and below.
    static func waveformSide(closedHeight: CGFloat) -> CGFloat {
        max(closedHeight - 12, minWaveformSide)
    }
    /// The progress row, 10.9 pt below the art.
    static let progressHeight: CGFloat = 16
    static let progressTop: CGFloat = 10.9
    static let timeSize: CGFloat = 10.5
    static let timeToBar: CGFloat = 5.4
    /// As tall as the digits beside it (their cap height), and centred on them.
    static let barThickness: CGFloat = NSFont.systemFont(ofSize: timeSize, weight: .medium).capHeight
    /// The controls' centres are 105.6 pt below the top of the art.
    static let controlsTop: CGFloat = 9.9
    /// Centre to centre: Apple's three controls are 75.3 pt apart. More share the width.
    static let controlPitch: CGFloat = 75.3
    /// Art top to the island's bottom edge: 136.4 pt.
    static let bottomInset: CGFloat = 12
    /// Art to controls with a play button in the row, until it's been measured.
    static let usualHeight: CGFloat = 124
    static let bottomCornerRadius: CGFloat = 36
    /// The press circle behind a control (the iPhone's, sized to these controls).
    static let pressCircle: CGFloat = 50
    /// The open island's shadow (fitted to the iPhone's).
    static let shadowRadius: CGFloat = 19.2
}

/// Where the notch meets the top of the screen its corners curve like the hardware notch's
/// own corners: ~8 pt, measured from a photo of a 14" MacBook Pro (8.0 and 8.7 pt by two
/// methods). Closed and open, so the corners don't change size as the notch opens.
let notchTopCornerRadius: CGFloat = 8

/// How wide the open island is. Like Apple's, the same size in points on every Mac: Apple's
/// island is 285 pt on both the 14" and the 16" (measured from screenshots of each).
enum OpenNotchWidth: String, CaseIterable, Defaults.Serializable {
    /// Apple's MacBook island.
    case apple
    /// Wider, to suit the MacBook notch: Apple's island grows 5x from its 57 pt camera pill,
    /// which from a 185 pt notch would be ~1000 pt, so this is twice the notch instead (as the
    /// app measures a 14" MacBook Pro's, 189 pt). The stored name is from when it followed
    /// each Mac's notch.
    case matchNotch

    static let largeIslandWidth: CGFloat = 378

    /// The island's width, without the top corners.
    var islandWidth: CGFloat {
        switch self {
        case .apple: return OpenPlayer.islandWidth
        case .matchNotch: return Self.largeIslandWidth
        }
    }

    /// The widest island any setting gives; the window is sized to fit it.
    static var widestIslandWidth: CGFloat { allCases.map(\.islandWidth).max() ?? largeIslandWidth }
}

/// The setting for displays without a notch.
enum ExternalDisplayStyle: String, CaseIterable, Defaults.Serializable {
    case notch
    case island
    /// Apple's island, but narrower while playing: the cover beside the waveform.
    case capsule
}

/// How one screen draws it: a notch hanging from the top edge, or a floating island (Apple's,
/// or the capsule: the same island, narrower while playing).
enum NotchStyle: Equatable {
    case notch
    case island
    case capsule

    /// The island or the capsule: both float below the top edge.
    var isIsland: Bool { self != .notch }

    /// Screens with a camera notch always get the notch; others follow the setting.
    static func resolve(screenHasNotch: Bool, setting: ExternalDisplayStyle) -> NotchStyle {
        if screenHasNotch { return .notch }
        switch setting {
        case .notch: return .notch
        case .island: return .island
        case .capsule: return .capsule
        }
    }

    /// The style for this screen (the main screen if nil) under the current setting.
    @MainActor static func current(screenUUID: String?) -> NotchStyle {
        #if DEBUG
        // `-debugForceIsland YES`: the island on a notched screen too, to compare it with
        // Apple's at the same Retina scale (move it off the camera with -debugIslandOffsetX).
        if UserDefaults.standard.bool(forKey: "debugForceIsland") { return .island }
        #endif
        let hasNotch = notchScreen(screenUUID)?.hasCameraNotch ?? false
        return resolve(screenHasNotch: hasNotch, setting: Defaults[.externalDisplayStyle])
    }
}

/// Each floating style's three sizes, in one place: empty, playing (closed, with the cover and
/// waveform) and open. The Dynamic Island's are Apple's, and haven't changed since before the
/// capsule; the capsule is the same island, narrower only while playing. Tests pin every value.
struct IslandLook: Equatable {
    let empty: CGSize
    let playing: CGSize
    let open: CGSize

    /// Apple's, measured on the 14" PROLED MacBook Pro: 57.5 x 31 empty, 133 x 33 playing (it
    /// grows 2 pt upwards: its bottom stays where the empty pill's is), 285 x 152 open.
    static let dynamicIsland = IslandLook(
        empty: CGSize(width: 57.5, height: 31),
        playing: CGSize(width: 133, height: 33),
        open: CGSize(width: 285, height: 152))
    /// The Dynamic Island, but 85 pt playing, so the cover sits 26 pt from the waveform
    /// instead of either side of a camera there isn't.
    static let capsule = IslandLook(
        empty: dynamicIsland.empty,
        playing: CGSize(width: 85, height: dynamicIsland.playing.height),
        open: dynamicIsland.open)

    /// The look for a floating style (nil for the notch).
    static func of(_ style: NotchStyle) -> IslandLook? {
        switch style {
        case .notch: nil
        case .island: dynamicIsland
        case .capsule: capsule
        }
    }
}

/// The floating island on displays without a notch, measured from Apple's on the 14" PROLED
/// MacBook Pro (screenshots at 1512 pt wide). It doesn't touch the top edge: a capsule a few
/// points down when closed, a rounded rectangle when open. Its outer sizes are `IslandLook`'s.
enum IslandSizes {
    /// The closed pill, empty (both styles).
    static let idleWidth: CGFloat = IslandLook.dynamicIsland.empty.width
    static let closedHeight: CGFloat = IslandLook.dynamicIsland.empty.height
    /// The Dynamic Island's closed pill with the cover and waveform.
    static let playerWidth: CGFloat = IslandLook.dynamicIsland.playing.width
    /// The capsule's.
    static let capsulePlayerWidth: CGFloat = IslandLook.capsule.playing.width
    static func playerWidth(for style: NotchStyle) -> CGFloat {
        (IslandLook.of(style) ?? .dynamicIsland).playing.width
    }
    static let playerHeight: CGFloat = IslandLook.dynamicIsland.playing.height
    /// Pill edge to the content, empty or playing.
    static let closedSideInset: CGFloat = 11
    /// Pill edge to the cover and to the waveform: Apple's 11.5 and 11.1 pt, measured at the
    /// same Retina scale on a 14" MacBook Pro.
    static let closedArtInset: CGFloat = 11.5
    static let closedWaveformInset: CGFloat = 11.1
    /// The closed cover: Apple's ~20.3 pt, centred (6.4 pt above and below).
    static let closedArtSize: CGFloat = 20.25
    /// The closed waveform is smaller than the cover: Apple's 16 x 12 pt.
    static let closedWaveformSize = CGSize(width: 16, height: 12)
    /// Screen top to the closed pill's bottom: 39.3 pt, empty or playing.
    static let closedBottom: CGFloat = 39.3
    /// Screen top to the island: 8.3 pt closed (6.3 pt with the player), 6 pt open.
    static let closedTopGap: CGFloat = closedBottom - closedHeight
    static let openTopGap: CGFloat = 6
    /// Island top to the open cover's top (Apple's: ~17 pt).
    static let openTopInset: CGFloat = OpenPlayer.sideInset
    /// The open island is Apple's 285 pt, whatever the notch width setting says (that one is
    /// for the notch); 16 pt above the art, then the same 136.4 pt as the notch's player.
    static let openWidth: CGFloat = IslandLook.dynamicIsland.open.width
    static let openHeight: CGFloat = IslandLook.dynamicIsland.open.height
    /// Open corners: the same as the open notch's bottom ones.
    static let openCornerRadius: CGFloat = OpenPlayer.bottomCornerRadius

    static func topGap(open: Bool) -> CGFloat { open ? openTopGap : closedTopGap }
    /// Gap above a closed pill of this height (the bottom stays put).
    static func closedTopGap(height: CGFloat) -> CGFloat { closedBottom - height }
}

/// The open notch: the island plus the top corners on each side; 32 pt for the camera housing,
/// then 136.4 pt. The open island has no top corners and starts just above the art.
func openNotchSize(style: NotchStyle = .notch) -> CGSize {
    switch style {
    case .notch:
        return .init(width: Defaults[.openNotchWidth].islandWidth + 2 * notchTopCornerRadius, height: openNotchHeight)
    case .island, .capsule:
        return IslandLook.of(style)!.open
    }
}
let openNotchHeight: CGFloat = 168
/// Room around the open island for its shadow, which fades out by ~40 pt below it (fitted to the
/// iPhone's), with some to spare so it fades out completely (measured on screen).
let islandShadowMargin: CGFloat = 60
/// The window fits the widest open island plus room for its shadow. What's outside the island
/// is see-through and passes clicks through.
let windowSize: CGSize = .init(
    width: OpenNotchWidth.widestIslandWidth + 2 * notchTopCornerRadius + 2 * islandShadowMargin,
    height: openNotchHeight + islandShadowMargin)
let cornerRadiusInsets: (opened: (top: CGFloat, bottom: CGFloat), closed: (top: CGFloat, bottom: CGFloat)) = (opened: (top: notchTopCornerRadius, bottom: OpenPlayer.bottomCornerRadius), closed: (top: notchTopCornerRadius, bottom: 14))

enum MusicPlayerImageSizes {
    static let cornerRadiusInset: (opened: CGFloat, closed: CGFloat) = (opened: OpenPlayer.artCornerRadius, closed: 4.0)
    static let size = (opened: CGSize(width: OpenPlayer.artSize, height: OpenPlayer.artSize), closed: CGSize(width: 20, height: 20))
}

/// The album cover's rounded square. Its corner radius follows its width, from the closed
/// cover's to the open player's, so both copies of the cover have the same corners at every
/// size while the notch opens or closes.
struct AlbumArtShape: Shape {
    func path(in rect: CGRect) -> Path {
        let closed = MusicPlayerImageSizes.size.closed.width
        let opened = MusicPlayerImageSizes.size.opened.width
        let t = min(max((rect.width - closed) / max(opened - closed, 1), 0), 1)
        let closedRadius = MusicPlayerImageSizes.cornerRadiusInset.closed
        let openRadius = MusicPlayerImageSizes.cornerRadiusInset.opened
        let radius = closedRadius + (openRadius - closedRadius) * t
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
    }
}

/// The screen the notch is on: the one with this UUID, or the main screen if none is given.
/// (A UUID that matches no connected screen gives nil, not the main screen.)
@MainActor func notchScreen(_ screenUUID: String?) -> NSScreen? {
    guard let uuid = screenUUID else { return NSScreen.main }
    return NSScreen.screen(withUUID: uuid)
}

@MainActor func getScreenFrame(_ screenUUID: String? = nil) -> CGRect? {
    notchScreen(screenUUID)?.frame
}

@MainActor func getClosedNotchSize(screenUUID: String? = nil) -> CGSize {
    if let look = IslandLook.of(NotchStyle.current(screenUUID: screenUUID)) {
        return look.empty
    }

    // Default notch size, to avoid using optionals
    var notchHeight: CGFloat = Defaults[.nonNotchHeight]
    var notchWidth: CGFloat = 185

    if let screen = notchScreen(screenUUID) {
        // Calculate and set the exact width of the notch
        if let topLeftNotchpadding: CGFloat = screen.auxiliaryTopLeftArea?.width,
           let topRightNotchpadding: CGFloat = screen.auxiliaryTopRightArea?.width
        {
            notchWidth = screen.frame.width - topLeftNotchpadding - topRightNotchpadding + 4
        }

        // Check if the Mac has a notch
        if screen.hasCameraNotch {
            // This is a display WITH a notch - use notch height settings
            notchHeight = Defaults[.notchHeight]
            if Defaults[.notchHeightMode] == .matchRealNotchSize {
                notchHeight = screen.safeAreaInsets.top
            } else if Defaults[.notchHeightMode] == .matchMenuBar {
                notchHeight = screen.menuBarHeight
            }
        } else {
            // This is a display WITHOUT a notch - use non-notch height settings
            notchHeight = Defaults[.nonNotchHeight]
            if Defaults[.nonNotchHeightMode] == .matchMenuBar {
                notchHeight = screen.menuBarHeight
            }
        }
    }

    return .init(width: notchWidth, height: notchHeight)
}
