//
//  NotchGeometryTests.swift
//  DynamicNotchTests
//
//  The notch's and the island's sizes, worked out apart from the view.
//

import CoreGraphics
import Testing
@testable import DynamicNotch

@Suite("Notch and island geometry")
struct NotchGeometryTests {
    private func notch(open: Bool = false, playing: Bool = true, height: CGFloat = 32) -> NotchGeometry {
        NotchGeometry(style: .notch, isOpen: open, closedHeight: height, closedWidth: 185, showsClosedPlayer: playing)
    }

    private func island(open: Bool = false, playing: Bool = true, style: NotchStyle = .island) -> NotchGeometry {
        NotchGeometry(style: style, isOpen: open, closedHeight: 31, closedWidth: 57.5, showsClosedPlayer: playing)
    }

    @Test func closedNotchCoverAndWaveformSit6PtInFromTopAndBottom() {
        let g = notch(height: 32)
        #expect(g.closedArtSize == 20)
        #expect(g.waveformWidth == 20)
        #expect(g.waveformHeight == 20)
        #expect(g.closedPlayerHeight == 32)
        #expect(g.closedPlayerMiddleWidth == 185 - cornerRadiusInsets.closed.top)
    }

    @Test func aHiddenNotchHasNoRoomForItsPlayer() {
        let g = notch(height: 0)
        #expect(g.closedArtSize == 0)
        #expect(g.waveformWidth == 0)
    }

    @Test func notchCornersFollowOpenAndClosed() {
        #expect(notch(open: false).topCornerRadius == cornerRadiusInsets.closed.top)
        #expect(notch(open: false).bottomCornerRadius == cornerRadiusInsets.closed.bottom)
        #expect(notch(open: true).topCornerRadius == cornerRadiusInsets.opened.top)
        #expect(notch(open: true).bottomCornerRadius == cornerRadiusInsets.opened.bottom)
        #expect(notch().topGap == 0)
    }

    @Test func closedIslandIsACapsuleThatGrowsWithThePlayer() {
        #expect(island(playing: false).islandClosedHeight == IslandSizes.closedHeight)
        #expect(island(playing: true).islandClosedHeight == IslandSizes.playerHeight)
        #expect(island(playing: true).bottomCornerRadius == IslandSizes.playerHeight / 2)
        #expect(island().topCornerRadius == 0)
        #expect(island(open: true).bottomCornerRadius == IslandSizes.openCornerRadius)
    }

    private func closedPlayerWidth(_ g: NotchGeometry) -> CGFloat {
        g.closedArtLeading + g.closedArtSize + NotchGeometry.closedPlayerSpacing
            + g.closedPlayerMiddleWidth + NotchGeometry.closedPlayerSpacing + g.waveformWidth
            + g.closedWaveformTrailing + 2 * g.horizontalInset
    }

    @Test func closedIslandPlayerIsApples133PtPill() {
        #expect(abs(closedPlayerWidth(island()) - IslandSizes.playerWidth) < 0.001)
    }

    @Test func closedCapsulePlayerIs85PtWithTheCoverBesideTheWaveform() {
        let g = island(style: .capsule)
        #expect(abs(closedPlayerWidth(g) - IslandSizes.capsulePlayerWidth) < 0.001)
        // Cover to waveform: about 26 pt, not the island's 74.
        let gap = 2 * NotchGeometry.closedPlayerSpacing + g.closedPlayerMiddleWidth
        #expect(abs(gap - 26.15) < 0.01)
    }

    @Test func capsuleIsTheIslandApartFromItsPlayingWidth() {
        let capsule = island(style: .capsule), apple = island()
        #expect(capsule.isIsland)
        #expect(capsule.islandClosedHeight == apple.islandClosedHeight)
        #expect(capsule.topGap == apple.topGap)
        #expect(island(playing: false, style: .capsule).idleContentWidth == island(playing: false).idleContentWidth)
        #expect(openNotchSize(style: .capsule) == openNotchSize(style: .island))
    }

    @Test func islandFloatsBelowTheTopEdge() {
        #expect(island(open: true).topGap == IslandSizes.openTopGap)
        #expect(island(playing: true).topGap == IslandSizes.closedTopGap(height: IslandSizes.playerHeight))
        #expect(island(playing: false).topGap == IslandSizes.closedTopGap(height: IslandSizes.closedHeight))
    }

    @Test func chinWidensForTheClosedPlayer() {
        #expect(notch(playing: false).chinWidth == 185)
        let expected: CGFloat = 185 + 20 + 20 + 20
        #expect(notch(playing: true, height: 32).chinWidth == expected)
    }
}
