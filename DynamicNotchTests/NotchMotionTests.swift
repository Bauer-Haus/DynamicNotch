//
//  NotchMotionTests.swift
//  DynamicNotchTests
//
//  The curve every notch move follows, and the places the cover and waveform move between.
//

import CoreGraphics
import Testing
@testable import DynamicNotch

@Suite("Notch motion")
struct NotchMotionTests {
    private let frame = 1.0 / 120

    private func at(_ time: Double, from: Double = 0, velocity: Double = 0, to: Double = 1) -> (position: Double, velocity: Double) {
        NotchMotion.move(from: from, velocity: velocity, to: to, after: time)
    }

    @Test func startsWhereItIsAndLandsExactly() {
        #expect(at(0).position == 0)
        #expect(at(NotchMotion.duration).position == 1)
        #expect(at(NotchMotion.duration).velocity == 0)
        // It eases into its landing: no jump on the last frame.
        #expect(at(NotchMotion.duration - frame).position > 0.9999)
    }

    @Test func neverOvershootsOrTurnsBackFromRest() {
        var last = 0.0
        for step in 0 ... Int(NotchMotion.duration / frame) {
            let now = at(Double(step) * frame).position
            #expect(now >= last && now <= 1)
            last = now
        }
    }

    @Test func reportsItsRealSpeed() {
        for time in stride(from: 0.02, to: NotchMotion.duration - 0.02, by: 0.02) {
            let measured = (at(time + 1e-5, velocity: 3).position - at(time - 1e-5, velocity: 3).position) / 2e-5
            #expect(abs(at(time, velocity: 3).velocity - measured) < 0.001)
        }
    }

    /// Interrupted at any moment, the next frame carries straight on: no jump and no jolt.
    @Test(arguments: [0.03, 0.08, 0.13, 0.2, 0.3])
    func anInterruptedMoveKeepsItsPlaceAndSpeed(at time: Double) {
        let before = at(time)
        let after = NotchMotion.move(from: before.position, velocity: before.velocity, to: 0.0, after: 0)
        #expect(abs(after.position - before.position) < 1e-9)
        #expect(abs(after.velocity - before.velocity) < 1e-9)
        let landed = NotchMotion.move(from: before.position, velocity: before.velocity, to: 0.0, after: NotchMotion.duration)
        #expect(landed.position == 0)
    }

    /// The pose moves together: apart from the bottom edge, every part is the same share of the
    /// way there.
    @Test func everyPartOfThePoseMovesTogether() {
        var from = NotchPose(), to = NotchPose()
        (from.width, from.height, from.bottomRadius) = (193, 32, 14)
        (to.width, to.height, to.bottomRadius) = (394, 168, 36)
        let now = NotchMotion.move(from: from, velocity: .zero, to: to, after: 0.1).position
        let done = (now.width - 193) / (394 - 193)
        #expect(done > 0.2 && done < 0.8)
        #expect((now.height - 32) / (168 - 32) > done)
        #expect(abs((now.bottomRadius - 14) / (36 - 14) - done) < 1e-9)
    }
}

@Suite("Cover and waveform places")
struct CoverPlaceTests {
    private func geometry(_ style: NotchStyle, open: Bool = false) -> NotchGeometry {
        let empty = IslandLook.of(style)?.empty ?? CGSize(width: 185, height: 32)
        return NotchGeometry(style: style, isOpen: open, closedHeight: empty.height, closedWidth: empty.width, showsClosedPlayer: !open)
    }

    private func pose(_ g: NotchGeometry) -> NotchPose {
        let size = g.outlineSize(playerHeight: OpenPlayer.usualHeight)
        var pose = NotchPose()
        pose.width = size.width
        pose.height = size.height
        pose.player = g.isOpen ? 1 : 0
        return pose
    }

    @Test(arguments: [NotchStyle.island, .capsule])
    func outlineIsTheLooksSize(style: NotchStyle) {
        let look = IslandLook.of(style)!
        let playing = geometry(style).outlineSize(playerHeight: 0)
        #expect(abs(playing.width - look.playing.width) < 0.001)
        #expect(playing.height == look.playing.height)
        #expect(geometry(style, open: true).outlineSize(playerHeight: OpenPlayer.usualHeight) == look.open)
    }

    @Test func closedIslandPlacesAreApples() {
        let g = geometry(.island)
        let cover = g.coverFrame(pose(g)), waveform = g.waveformFrame(pose(g))
        #expect(abs(cover.minX + 133 / 2 - IslandSizes.closedArtInset) < 0.001)
        #expect(abs(133 / 2 - waveform.maxX - IslandSizes.closedWaveformInset) < 0.001)
        #expect(abs(cover.midY - 33 / 2) < 0.001 && abs(waveform.midY - 33 / 2) < 0.001)
        #expect(cover.width == IslandSizes.closedArtSize && waveform.size == IslandSizes.closedWaveformSize)
    }

    @Test(arguments: [NotchStyle.notch, .island, .capsule])
    func openCoverSitsAtTheOpenMargins(style: NotchStyle) {
        let g = geometry(style, open: true)
        let cover = g.coverFrame(pose(g))
        #expect(cover.size == MusicPlayerImageSizes.size.opened)
        #expect(cover.minX == -g.openContentWidth / 2 && cover.minY == g.openTopInset)
    }

    /// Opening and closing, with or without music: no edge goes past its final place, the bottom
    /// is never left trailing the sides, and all three land together.
    @Test(arguments: [NotchStyle.notch, .island, .capsule], [true, false])
    func allThreeSidesArriveTogether(style: NotchStyle, playing: Bool) {
        var shut = geometry(style)
        shut.showsClosedPlayer = playing
        let open = pose(geometry(style, open: true)), closed = pose(shut)
        for (from, to) in [(open, closed), (closed, open)] {
            var last = (side: CGFloat.infinity, bottom: CGFloat.infinity)
            for time in stride(from: 0, through: NotchMotion.duration + 0.01, by: 1.0 / 120) {
                let now = NotchMotion.move(from: from, velocity: .zero, to: to, after: time).position
                let way: CGFloat = to.width > from.width ? 1 : -1
                let side = (to.width - now.width) / 2 * way, bottom = (to.height - now.height) * way
                #expect(side >= 0 && bottom >= 0 && side <= last.side && bottom <= last.bottom)
                // Once the eye can compare them, they have the same few points left to go.
                if time >= 0.2 { #expect(bottom - side < 3, "at \(time)") }
                last = (side, bottom)
            }
            #expect(last.side == 0 && last.bottom == 0)
        }
    }

    /// Interrupted, the bottom edge keeps its place and speed too, though its spring changes.
    @Test func theBottomTurnsRoundSmoothly() {
        let open = pose(geometry(.notch, open: true)), closed = pose(geometry(.notch))
        let before = NotchMotion.move(from: closed, velocity: .zero, to: open, after: 0.13)
        let after = NotchMotion.move(from: before.position, velocity: before.velocity, to: closed, after: 0)
        #expect(abs(after.position.height - before.position.height) < 1e-9)
        #expect(abs(after.velocity.height - before.velocity.height) < 1e-6)
        #expect(before.velocity.height > 0)
    }

    @Test func aClickMayMoveAsLongAsItEndsOnTheNotch() {
        let size = CGSize(width: 265, height: 32)
        #expect(NotchView.isClick(endingAt: CGPoint(x: 130, y: 16), in: size))
        #expect(NotchView.isClick(endingAt: CGPoint(x: 130, y: 40), in: size))
        #expect(!NotchView.isClick(endingAt: CGPoint(x: 130, y: 80), in: size))
        #expect(!NotchView.isClick(endingAt: CGPoint(x: -30, y: 16), in: size))
    }

    /// Neither may poke out of the outline on the way, there or back.
    @Test(arguments: [NotchStyle.notch, .island, .capsule], [true, false])
    func theyStayInsideTheOutline(style: NotchStyle, playing: Bool) {
        var shut = geometry(style)
        shut.showsClosedPlayer = playing
        let open = geometry(style, open: true)
        for (g, from, to) in [(open, pose(shut), pose(open)), (shut, pose(open), pose(shut))] {
            for time in stride(from: 0, through: NotchMotion.duration, by: 1.0 / 120) {
                let now = NotchMotion.move(from: from, velocity: .zero, to: to, after: time).position
                let outline = CGRect(x: -now.width / 2, y: 0, width: now.width, height: now.height)
                #expect(outline.contains(g.coverFrame(now)))
                #expect(outline.contains(g.waveformFrame(now)))
            }
        }
    }
}
