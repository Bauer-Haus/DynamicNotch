//
//  NotchGeometry.swift
//  DynamicNotch
//
//  The notch's sizes for one moment: corners, insets, the closed player's parts. Worked out
//  from the style (notch or island), whether it's open, and the closed notch's size, so the
//  view only lays things out.
//

import CoreGraphics
import Foundation

struct NotchGeometry {
    var style: NotchStyle
    var isOpen: Bool
    /// The closed notch's height (0 while hidden for a full-screen app).
    var closedHeight: CGFloat
    var closedWidth: CGFloat
    /// The closed player (cover and waveform) is showing.
    var showsClosedPlayer: Bool

    var isIsland: Bool { style.isIsland }

    /// Spacing between the closed island player's cover, middle and waveform.
    static let closedPlayerSpacing: CGFloat = 8

    /// The closed notch's cover and waveform: 6 pt in from its top and bottom.
    private var notchContentSide: CGFloat { max(0, closedHeight - 12) }

    /// The closed island's height: Apple's pill is 2 pt taller with the player in it.
    var islandClosedHeight: CGFloat {
        showsClosedPlayer ? IslandSizes.playerHeight : IslandSizes.closedHeight
    }

    /// Height of the closed player row: the island's pill, or the notch.
    var closedPlayerHeight: CGFloat {
        isIsland ? IslandSizes.playerHeight : closedHeight
    }

    var topCornerRadius: CGFloat {
        if isIsland { return 0 }
        return isOpen ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.top
    }

    var bottomCornerRadius: CGFloat {
        if isIsland {
            // Closed: a capsule.
            return isOpen ? IslandSizes.openCornerRadius : islandClosedHeight / 2
        }
        return isOpen ? cornerRadiusInsets.opened.bottom : cornerRadiusInsets.closed.bottom
    }

    /// Side padding of the notch's content: room for the top corners when open, the bottom
    /// corners when closed. The island has no top corners, and the closed pill's cover and
    /// waveform sit close to its ends like Apple's.
    var horizontalInset: CGFloat {
        if isIsland { return isOpen ? 0 : IslandSizes.closedSideInset }
        return isOpen ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.bottom
    }

    /// The gap above the island (it floats below the top edge); the notch has none.
    var topGap: CGFloat {
        guard isIsland else { return 0 }
        return isOpen ? IslandSizes.openTopGap : IslandSizes.closedTopGap(height: islandClosedHeight)
    }

    /// Side of the closed cover square.
    var closedArtSize: CGFloat {
        isIsland ? IslandSizes.closedArtSize : notchContentSide
    }

    /// Width of the waveform slot on the right of the closed notch: the album-art square.
    /// The bars are as tall as the art and, at Apple's proportions, ~0.94 of that wide.
    var waveformWidth: CGFloat {
        isIsland ? IslandSizes.closedWaveformSize.width : notchContentSide
    }

    /// Height of the closed waveform: the art's on the notch, shorter on the island.
    var waveformHeight: CGFloat {
        isIsland ? IslandSizes.closedWaveformSize.height : notchContentSide
    }

    /// Width between the closed cover and waveform: the camera notch, or on the island enough
    /// to make Apple's 133 pt pill (the capsule's 85 pt).
    var closedPlayerMiddleWidth: CGFloat {
        if isIsland {
            return max(0, IslandSizes.playerWidth(for: style) - IslandSizes.closedArtInset
                - IslandSizes.closedWaveformInset
                - closedArtSize - waveformWidth - 2 * Self.closedPlayerSpacing)
        }
        return closedWidth - cornerRadiusInsets.closed.top
    }

    /// Extra space at the island's ends: Apple's cover and waveform insets, beyond the side inset.
    var closedArtLeading: CGFloat {
        isIsland ? IslandSizes.closedArtInset - IslandSizes.closedSideInset : 0
    }
    var closedWaveformTrailing: CGFloat {
        isIsland ? IslandSizes.closedWaveformInset - IslandSizes.closedSideInset : 0
    }

    /// The empty closed notch's content: the island's pill, or the notch less its corners.
    var idleContentWidth: CGFloat {
        isIsland ? IslandSizes.idleWidth - 2 * IslandSizes.closedSideInset : closedWidth - 20
    }

    /// The open player's top margin: below the menu bar or camera, or the island's own margin.
    var openTopInset: CGFloat {
        isIsland ? IslandSizes.openTopInset : max(24, closedHeight)
    }

    /// Width of the strip under the closed notch down to the menu bar's bottom.
    var chinWidth: CGFloat {
        showsClosedPlayer ? closedWidth + notchContentSide + waveformWidth + 20 : closedWidth
    }

    // MARK: - The outline

    /// The closed notch's or pill's width, with the cover and waveform in it or empty.
    var closedOutlineWidth: CGFloat {
        guard showsClosedPlayer else {
            return idleContentWidth + 2 * closedSideInset
        }
        return closedPlayerWidth
    }

    /// Side padding when closed, whether or not it's closed now.
    private var closedSideInset: CGFloat {
        isIsland ? IslandSizes.closedSideInset : cornerRadiusInsets.closed.bottom
    }

    /// The closed width with the cover and waveform in it.
    var closedPlayerWidth: CGFloat {
        2 * closedSideInset + closedArtLeading + closedArtSize + closedPlayerMiddleWidth
            + 2 * Self.closedPlayerSpacing + waveformWidth + closedWaveformTrailing
    }

    /// The open player's width: Apple's margins, inside the notch's top corners.
    var openContentWidth: CGFloat {
        openNotchSize(style: style).width - 2 * openContentInset
    }
    private var openContentInset: CGFloat {
        OpenPlayer.sideInset + (isIsland ? 0 : cornerRadiusInsets.opened.top)
    }

    /// The outline's size for a player this tall (it depends on the controls chosen).
    func outlineSize(playerHeight: CGFloat) -> CGSize {
        if isOpen {
            return CGSize(width: openNotchSize(style: style).width,
                          height: openTopInset + playerHeight + OpenPlayer.bottomInset)
        }
        return CGSize(width: closedOutlineWidth, height: isIsland ? islandClosedHeight : closedHeight)
    }

    // MARK: - The cover's and waveform's places

    // Measured from the top centre of the notch. `progress` goes from the closed place (0) to
    // the open one (1). The closed places hold on to the pill's ends while it grows to size.

    /// The open player's size as the notch opens and closes: it shrinks with the outline, about
    /// the top centre, so the edges never cut through it from the sides.
    func openScale(_ pose: NotchPose) -> CGFloat {
        min(max(pose.width / openNotchSize(style: style).width, 0), 1)
    }

    func coverFrame(_ progress: CGFloat, pose: NotchPose) -> CGRect {
        let end = min(pose.width, closedPlayerWidth) / 2
        let closed = CGRect(
            x: -end + closedSideInset + closedArtLeading,
            y: (min(pose.height, closedPlayerHeight) - closedArtSize) / 2,
            width: closedArtSize, height: closedArtSize)
        let open = CGRect(
            x: -openContentWidth / 2, y: openTopInset,
            width: OpenPlayer.artSize, height: OpenPlayer.artSize)
        return closed.moved(progress, to: open.scaled(openScale(pose)))
    }

    func waveformFrame(_ progress: CGFloat, pose: NotchPose) -> CGRect {
        let end = min(pose.width, closedPlayerWidth) / 2
        let closed = CGRect(
            x: end - closedSideInset - closedWaveformTrailing - waveformWidth,
            y: (min(pose.height, closedPlayerHeight) - waveformHeight) / 2,
            width: waveformWidth, height: waveformHeight)
        let side = OpenPlayer.waveformSide(closedHeight: closedHeight)
        // The island's bars spread across whatever width they're given; this much of a square
        // gives them the open waveform's usual spacing.
        let width = isIsland ? side * Self.barsWidthRatio : side
        let open = CGRect(
            x: openContentWidth / 2 - side / 2 - width / 2,
            y: openTopInset + max(0, OpenPlayer.waveformCentre - side / 2),
            width: width, height: side)
        return closed.moved(progress, to: open.scaled(openScale(pose)))
    }

    /// How much of a square the waveform's six bars take up: five pitches and a bar.
    private static let barsWidthRatio: CGFloat = 5 * 0.167 + 0.106
}

private extension CGRect {
    func scaled(_ scale: CGFloat) -> CGRect {
        CGRect(x: minX * scale, y: minY * scale, width: width * scale, height: height * scale)
    }

    func moved(_ progress: CGFloat, to other: CGRect) -> CGRect {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return CGRect(x: between(minX, other.minX), y: between(minY, other.minY),
                      width: between(width, other.width), height: between(height, other.height))
    }
}
