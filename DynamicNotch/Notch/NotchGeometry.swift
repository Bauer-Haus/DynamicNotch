//
//  NotchGeometry.swift
//  DynamicNotch
//
//  The notch's sizes for one moment: corners, insets, the closed player's parts. Worked out
//  from the style (notch or island), whether it's open, and the closed notch's size, so the
//  view only lays things out.
//

import CoreGraphics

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
}
