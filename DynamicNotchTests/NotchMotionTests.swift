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

    /// The bare notch is all but reached when the closed player starts growing out of it.
    @Test func isNearlyThereWhenTheClosedPlayerGrows() {
        #expect(at(0.28).position > 0.97)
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

    /// All of the pose moves together: every part is the same fraction of the way.
    @Test func everyPartOfThePoseMovesTogether() {
        var from = NotchPose(), to = NotchPose()
        (from.width, from.height, from.bottomRadius) = (193, 32, 14)
        (to.width, to.height, to.bottomRadius) = (394, 168, 36)
        let now = NotchMotion.move(from: from, velocity: .zero, to: to, after: 0.1).position
        let done = (now.width - 193) / (394 - 193)
        #expect(done > 0.2 && done < 0.8)
        #expect(abs((now.height - 32) / (168 - 32) - done) < 1e-9)
        #expect(abs((now.bottomRadius - 14) / (36 - 14) - done) < 1e-9)
    }

    @Test func aTripStartsFromTheClosedPlace() {
        var pose = NotchPose()
        pose.trips = 3
        #expect(pose.progress(ofTrip: 3) == 1)
        #expect(pose.progress(ofTrip: 4) == 0)
        pose.trips = 3.4
        #expect(abs(pose.progress(ofTrip: 4) - 0.4) < 1e-9)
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
        let cover = g.coverFrame(0, pose: pose(g)), waveform = g.waveformFrame(0, pose: pose(g))
        #expect(abs(cover.minX + 133 / 2 - IslandSizes.closedArtInset) < 0.001)
        #expect(abs(133 / 2 - waveform.maxX - IslandSizes.closedWaveformInset) < 0.001)
        #expect(abs(cover.midY - 33 / 2) < 0.001 && abs(waveform.midY - 33 / 2) < 0.001)
        #expect(cover.width == IslandSizes.closedArtSize && waveform.size == IslandSizes.closedWaveformSize)
    }

    @Test(arguments: [NotchStyle.notch, .island, .capsule])
    func openCoverSitsAtTheOpenMargins(style: NotchStyle) {
        let g = geometry(style, open: true)
        let cover = g.coverFrame(1, pose: pose(g))
        #expect(cover.size == MusicPlayerImageSizes.size.opened)
        #expect(cover.minX == -g.openContentWidth / 2 && cover.minY == g.openTopInset)
    }

    /// Neither may poke out of the outline on the way.
    @Test(arguments: [NotchStyle.notch, .island, .capsule])
    func theyStayInsideTheOutlineWhileOpening(style: NotchStyle) {
        let closed = geometry(style), open = geometry(style, open: true)
        for time in stride(from: 0, through: NotchMotion.duration, by: 1.0 / 120) {
            let now = NotchMotion.move(from: pose(closed), velocity: .zero, to: pose(open), after: time).position
            let progress = NotchMotion.move(from: 0.0, velocity: 0.0, to: 1.0, after: time).position
            let outline = CGRect(x: -now.width / 2, y: 0, width: now.width, height: now.height)
            #expect(outline.contains(open.coverFrame(progress, pose: now)))
            #expect(outline.contains(open.waveformFrame(progress, pose: now)))
        }
    }

    /// Closing, they stay in their open places and shrink with the outline: the sides used to
    /// close over the cover before it had faded.
    @Test(arguments: [NotchStyle.notch, .island, .capsule])
    func theSidesNeverCutThemWhileClosing(style: NotchStyle) {
        let open = geometry(style, open: true)
        var bare = geometry(style)
        bare.showsClosedPlayer = false
        for time in stride(from: 0, through: NotchMotion.duration, by: 1.0 / 120) {
            let now = NotchMotion.move(from: pose(open), velocity: .zero, to: pose(bare), after: time).position
            #expect(bare.coverFrame(1, pose: now).minX >= -now.width / 2)
            #expect(bare.waveformFrame(1, pose: now).maxX <= now.width / 2)
        }
    }
}
