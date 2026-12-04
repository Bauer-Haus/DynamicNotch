//
//  NotchOpenCloseTests.swift
//  DynamicNotchTests
//
//  Opening, closing and reopening the notch, and keeping its size right when screens or
//  settings change part way through.
//

import Defaults
import Foundation
import AppKit
import SwiftUI
import Testing
@testable import DynamicNotch

@Suite("Opening and closing the notch", .serialized)
@MainActor
struct NotchOpenCloseTests {
    private func openSize(_ vm: NotchViewModel) -> CGSize {
        openNotchSize(style: vm.style)
    }

    @Test func opensToTheOpenSize() {
        let vm = NotchViewModel()
        vm.open()
        #expect(vm.notchState == .open)
        #expect(vm.notchSize == openSize(vm))
        #expect(!vm.closedPlayerHeld && !vm.closedPlayerGrowing)
    }

    @Test func closesToTheClosedSize() {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        #expect(vm.notchState == .closed)
        #expect(vm.notchSize == vm.closedNotchSize)
    }

    /// Like the iPhone: the closed player waits for the bare notch, then grows out of it.
    @Test func closedPlayerWaitsThenGrowsOut() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        #expect(vm.closedPlayerHeld)
        #expect(!vm.closedPlayerGrowing)

        try await Task.sleep(for: .milliseconds(400))
        #expect(!vm.closedPlayerHeld)
        #expect(vm.closedPlayerGrowing)

        try await Task.sleep(for: .milliseconds(700))
        #expect(!vm.closedPlayerGrowing)
    }

    /// Opening again part way through a close: the rest of that close must not run.
    @Test func reopeningCancelsTheCloseInProgress() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(100))
        vm.open()
        #expect(!vm.closedPlayerHeld)

        try await Task.sleep(for: .milliseconds(1000))
        #expect(vm.notchState == .open)
        #expect(!vm.closedPlayerHeld && !vm.closedPlayerGrowing)
        #expect(vm.notchSize == openSize(vm))
    }

    /// Closing twice quickly: only the second close's timers apply.
    @Test func closingAgainRestartsTheGrowOut() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(200))
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(150))
        // 350 ms after the first close but only 150 ms after the second: still held.
        #expect(vm.closedPlayerHeld)
        try await Task.sleep(for: .milliseconds(250))
        #expect(!vm.closedPlayerHeld)
    }

    @Test func firstOpenMorphsFromTheClosedPlayer() {
        let vm = NotchViewModel()
        vm.open()
        #expect(vm.openMorphsFromClosedPlayer)
    }

    /// Reopened before the closed player came back: nothing to morph from.
    @Test func reopenBeforeTheClosedPlayerReturnsDoesNotWait() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(100))
        vm.open()
        #expect(!vm.openMorphsFromClosedPlayer)
    }

    /// Reopened while the closed player grows out, unlinked: nothing to morph from either.
    @Test func reopenWhileTheClosedPlayerGrowsDoesNotWait() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(400))
        #expect(vm.closedPlayerGrowing)
        vm.open()
        #expect(!vm.openMorphsFromClosedPlayer)
    }

    /// Once the close has fully settled, opening morphs again.
    @Test func reopenAfterTheCloseSettlesMorphs() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(1000))
        vm.open()
        #expect(vm.openMorphsFromClosedPlayer)
    }

    /// Tapping an open notch calls open again; that mustn't change how it opened.
    @Test func openingWhenOpenKeepsHowItOpened() async throws {
        let vm = NotchViewModel()
        vm.open()
        vm.close()
        try await Task.sleep(for: .milliseconds(100))
        vm.open()
        vm.open()
        #expect(!vm.openMorphsFromClosedPlayer)
    }

    @Test func closingWhenClosedChangesNothing() {
        let vm = NotchViewModel()
        vm.close()
        #expect(vm.notchState == .closed)
        #expect(!vm.closedPlayerHeld)
        #expect(vm.notchSize == vm.closedNotchSize)
    }

    /// A screen or setting change while open used to shrink the notch to its closed size
    /// while it stayed open.
    @Test func screenChangeKeepsAnOpenNotchOpenSized() {
        let vm = NotchViewModel()
        vm.open()
        vm.refreshSizes()
        #expect(vm.notchState == .open)
        #expect(vm.notchSize == openSize(vm))
    }

    @Test func screenChangeKeepsAClosedNotchClosedSized() {
        let vm = NotchViewModel()
        vm.refreshSizes()
        #expect(vm.notchSize == vm.closedNotchSize)
    }

    @Test func changingTheOpenWidthResizesAnOpenNotch() async throws {
        let saved = Defaults[.openNotchWidth]
        let savedStyle = Defaults[.externalDisplayStyle]
        defer {
            Defaults[.openNotchWidth] = saved
            Defaults[.externalDisplayStyle] = savedStyle
        }
        // The notch's width setting; the island is always Apple's size.
        Defaults[.externalDisplayStyle] = .notch

        let vm = NotchViewModel()
        Defaults[.openNotchWidth] = .apple
        vm.open()
        #expect(vm.notchSize.width == OpenPlayer.islandWidth + 2 * notchTopCornerRadius)

        Defaults[.openNotchWidth] = .matchNotch
        try await Task.sleep(for: .milliseconds(100))
        #expect(vm.notchSize.width == OpenNotchWidth.largeIslandWidth + 2 * notchTopCornerRadius)
    }

    @Test func openNotchFitsInTheWindow() {
        for width in OpenNotchWidth.allCases {
            let island = width.islandWidth + 2 * notchTopCornerRadius
            #expect(island + 2 * islandShadowMargin <= windowSize.width)
        }
    }
}

@Suite("Open waveform")
struct OpenWaveformTests {
    /// The same square as the closed notch's waveform (the notch less 12 pt).
    @Test(arguments: [24.0, 32, 37, 38])
    func matchesTheClosedWaveform(closedHeight: CGFloat) {
        #expect(OpenPlayer.waveformSide(closedHeight: closedHeight) == closedHeight - 12)
    }

    @Test func neverVanishesWhenTheClosedNotchIsTiny() {
        #expect(OpenPlayer.waveformSide(closedHeight: 0) == OpenPlayer.minWaveformSide)
        #expect(OpenPlayer.waveformSide(closedHeight: 15) == OpenPlayer.minWaveformSide)
    }
}

@Suite("Island on displays without a notch", .serialized)
@MainActor
struct IslandTests {
    @Test func screensWithANotchAlwaysGetTheNotch() {
        #expect(NotchStyle.resolve(screenHasNotch: true, setting: .island) == .notch)
        #expect(NotchStyle.resolve(screenHasNotch: true, setting: .notch) == .notch)
        #expect(NotchStyle.resolve(screenHasNotch: true, setting: .capsule) == .notch)
    }

    @Test func otherScreensFollowTheSetting() {
        #expect(NotchStyle.resolve(screenHasNotch: false, setting: .island) == .island)
        #expect(NotchStyle.resolve(screenHasNotch: false, setting: .notch) == .notch)
        #expect(NotchStyle.resolve(screenHasNotch: false, setting: .capsule) == .capsule)
    }

    /// Apple's PROLED MacBook island: 285 x 152 pt open, whatever the notch's width setting.
    @Test func openIslandIsApplesSize() {
        let saved = Defaults[.openNotchWidth]
        defer { Defaults[.openNotchWidth] = saved }
        for width in OpenNotchWidth.allCases {
            Defaults[.openNotchWidth] = width
            #expect(openNotchSize(style: .island) == CGSize(width: 285, height: 152))
        }
    }

    @Test func openIslandFitsInTheWindow() {
        let open = openNotchSize(style: .island)
        #expect(open.width + 2 * islandShadowMargin <= windowSize.width)
        #expect(IslandSizes.openTopGap + open.height <= windowSize.height)
    }

    /// Measured from Apple's 14" PROLED MacBook Pro: the playing pill is 133 x 33 pt, 6.3 pt
    /// down, the empty one 57.5 x 31 pt, 8.2 pt down; both end 39.3 pt below the top edge.
    @Test func closedIslandMatchesApple() {
        #expect(IslandSizes.playerHeight == 33)
        #expect(abs(IslandSizes.closedTopGap(height: IslandSizes.playerHeight) - 6.3) < 0.05)
        #expect(abs(IslandSizes.closedTopGap - 8.3) < 0.05)
        // The cover is centred, ~6.4 pt above and below.
        #expect(abs((IslandSizes.playerHeight - IslandSizes.closedArtSize) / 2 - 6.4) < 0.05)
        // The waveform sits centred too.
        #expect(IslandSizes.closedWaveformSize == CGSize(width: 16, height: 12))
    }

    /// Closed, a capsule: the corners are half its height, however large the radius asked.
    @Test func closedIslandIsACapsule() {
        let rect = CGRect(x: 0, y: 0, width: IslandSizes.idleWidth, height: IslandSizes.closedHeight)
        let shape = NotchShape(topCornerRadius: 0, bottomCornerRadius: 100, island: true)
        let capsule = RoundedRectangle(cornerRadius: IslandSizes.closedHeight / 2, style: .continuous)
        #expect(shape.path(in: rect).boundingRect == rect)
        #expect(shape.path(in: rect).description == capsule.path(in: rect).description)
    }

    /// The island doesn't touch the top edge, and doesn't hang a strip under the menu bar.
    @Test func islandHasNoChin() {
        let saved = Defaults[.externalDisplayStyle]
        defer { Defaults[.externalDisplayStyle] = saved }
        Defaults[.externalDisplayStyle] = .island
        guard let external = NSScreen.screens.first(where: { $0.safeAreaInsets.top <= 0 }),
              let uuid = external.displayUUID else { return }
        let vm = NotchViewModel(screenUUID: uuid)
        #expect(vm.style == .island)
        #expect(vm.closedNotchSize == CGSize(width: IslandSizes.idleWidth, height: IslandSizes.closedHeight))
        #expect(vm.chinHeight == 0)
        vm.open()
        #expect(vm.notchSize == openNotchSize(style: .island))
    }

    /// Switching the setting between the Dynamic Island and the capsule restyles the notch
    /// at once, so the playing pill takes the new width.
    @Test func switchingBetweenIslandAndCapsuleRestyles() async throws {
        let saved = Defaults[.externalDisplayStyle]
        defer { Defaults[.externalDisplayStyle] = saved }
        guard let external = NSScreen.screens.first(where: { $0.safeAreaInsets.top <= 0 }),
              let uuid = external.displayUUID else { return }
        Defaults[.externalDisplayStyle] = .capsule
        let vm = NotchViewModel(screenUUID: uuid)
        #expect(vm.style == .capsule)
        Defaults[.externalDisplayStyle] = .island
        try await Task.sleep(for: .milliseconds(100))
        #expect(vm.style == .island)
        #expect(vm.closedNotchSize == IslandLook.dynamicIsland.empty)
        Defaults[.externalDisplayStyle] = .capsule
        try await Task.sleep(for: .milliseconds(100))
        #expect(vm.style == .capsule)
    }

    @Test func switchingTheSettingRestylesAnOpenNotch() async throws {
        let saved = Defaults[.externalDisplayStyle]
        defer { Defaults[.externalDisplayStyle] = saved }
        guard let external = NSScreen.screens.first(where: { $0.safeAreaInsets.top <= 0 }),
              let uuid = external.displayUUID else { return }
        Defaults[.externalDisplayStyle] = .island
        let vm = NotchViewModel(screenUUID: uuid)
        vm.open()
        Defaults[.externalDisplayStyle] = .notch
        try await Task.sleep(for: .milliseconds(100))
        #expect(vm.style == .notch)
        #expect(vm.notchSize == openNotchSize(style: .notch))
    }
}

/// When the music stops while the notch is closed, the cover and waveform fade out first and
/// only then does the pill shrink: removed at once, they stayed in view for a moment inside
/// the shrinking capsule.
@Suite("Closed player leaving when the music stops", .serialized)
@MainActor
struct ClosedPlayerMusicStopTests {
    private func playing() -> NotchViewModel {
        let vm = NotchViewModel()
        vm.musicChanged(true)
        return vm
    }

    @Test func musicStartingShowsTheClosedPlayer() {
        let vm = playing()
        #expect(vm.musicShown)
        #expect(!vm.closedPlayerFadingOut)
    }

    @Test func stoppingFadesTheCoverAndWaveformBeforeThePillShrinks() async throws {
        let vm = playing()
        vm.musicChanged(false, fadeOut: 0.1)
        // Still in the pill, fading: the pill keeps its playing width meanwhile.
        #expect(vm.closedPlayerFadingOut)
        #expect(vm.musicShown)
        try await Task.sleep(for: .milliseconds(250))
        // Faded out, then removed: now the pill shrinks, with nothing left in it to show.
        #expect(!vm.musicShown)
        #expect(vm.closedPlayerFadingOut)
    }

    @Test func musicStartingAgainWhileFadingKeepsThePlayer() async throws {
        let vm = playing()
        vm.musicChanged(false, fadeOut: 0.1)
        vm.musicChanged(true)
        #expect(!vm.closedPlayerFadingOut)
        try await Task.sleep(for: .milliseconds(250))
        // The stop's removal was cancelled.
        #expect(vm.musicShown)
        #expect(!vm.closedPlayerFadingOut)
    }

    @Test func stoppingWhileOpenRemovesItAtOnce() {
        let vm = playing()
        vm.open()
        vm.musicChanged(false)
        #expect(!vm.musicShown)
        #expect(!vm.closedPlayerFadingOut)
    }

    @Test func nothingToFadeWhenNothingWasShowing() {
        let vm = NotchViewModel()
        vm.musicChanged(false)
        #expect(!vm.musicShown)
        #expect(!vm.closedPlayerFadingOut)
    }

    @Test func musicStartingAfterAFadeBringsItBackSolid() async throws {
        let vm = playing()
        vm.musicChanged(false, fadeOut: 0.05)
        try await Task.sleep(for: .milliseconds(150))
        vm.musicChanged(true)
        #expect(vm.musicShown)
        #expect(!vm.closedPlayerFadingOut)
    }
}

/// Every floating style's size, pinned. The Dynamic Island's are Apple's and the same as
/// before the capsule was added (v2.22); the capsule differs only while playing.
@Suite("Dynamic Island and capsule sizes")
@MainActor
struct IslandLookTests {
    @Test func dynamicIslandIsApplesSizeAsBeforeTheCapsule() {
        let look = IslandLook.dynamicIsland
        #expect(look.empty == CGSize(width: 57.5, height: 31))
        #expect(look.playing == CGSize(width: 133, height: 33))
        #expect(look.open == CGSize(width: 285, height: 152))
    }

    @Test func capsuleIsNarrowerOnlyWhilePlaying() {
        let look = IslandLook.capsule
        #expect(look.empty == IslandLook.dynamicIsland.empty)
        #expect(look.playing == CGSize(width: 85, height: 33))
        #expect(look.open == IslandLook.dynamicIsland.open)
    }

    @Test func eachStyleGetsItsOwnLook() {
        #expect(IslandLook.of(.island) == .dynamicIsland)
        #expect(IslandLook.of(.capsule) == .capsule)
        #expect(IslandLook.of(.notch) == nil)
    }

    @Test func sizesInUseComeFromTheLook() {
        for style in [NotchStyle.island, .capsule] {
            let look = IslandLook.of(style)!
            #expect(openNotchSize(style: style) == look.open)
            #expect(IslandSizes.playerWidth(for: style) == look.playing.width)
            let g = NotchGeometry(style: style, isOpen: false, closedHeight: look.empty.height,
                                  closedWidth: look.empty.width, showsClosedPlayer: true)
            let width = g.closedArtLeading + g.closedArtSize + NotchGeometry.closedPlayerSpacing
                + g.closedPlayerMiddleWidth + NotchGeometry.closedPlayerSpacing + g.waveformWidth
                + g.closedWaveformTrailing + 2 * g.horizontalInset
            #expect(abs(width - look.playing.width) < 0.001)
            #expect(g.islandClosedHeight == look.playing.height)
        }
    }

    /// The open island's height still adds up: below the 32 pt camera housing of the notch's
    /// 168 pt, plus the island's own top margin.
    @Test func openHeightAddsUp() {
        #expect(IslandLook.dynamicIsland.open.height == openNotchHeight - 32 + IslandSizes.openTopInset)
        #expect(IslandLook.dynamicIsland.open.width == OpenPlayer.islandWidth)
    }
}
