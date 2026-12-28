//
//  NotchMotion.swift
//  DynamicNotch
//
//  The engine behind every size change of the notch and the island. `NotchPose` is everything
//  that moves, as one set of numbers; `NotchMotion` is the one curve they all move on. Opening,
//  closing, the closed player growing out and the pill shrinking are all just a new pose.
//

import SwiftUI

/// Everything about the notch that animates, at one instant. It moves as a single vector, so no
/// part can run ahead of another, and an interrupted move carries on from exactly where it was.
struct NotchPose: Equatable, VectorArithmetic {
    private var values = SIMD16<Double>()

    private subscript(_ index: Int) -> CGFloat {
        get { values[index] }
        set { values[index] = newValue }
    }

    /// The black outline, and the gap between it and the top of the screen.
    var width: CGFloat { get { self[0] } set { self[0] = newValue } }
    var height: CGFloat { get { self[1] } set { self[1] = newValue } }
    var topGap: CGFloat { get { self[2] } set { self[2] = newValue } }
    var topRadius: CGFloat { get { self[3] } set { self[3] = newValue } }
    var bottomRadius: CGFloat { get { self[4] } set { self[4] = newValue } }
    var shadowOpacity: CGFloat { get { self[5] } set { self[5] = newValue } }
    var shadowRadius: CGFloat { get { self[6] } set { self[6] = newValue } }
    /// The whole notch: 0 while the island is hidden.
    var opacity: CGFloat { get { self[7] } set { self[7] = newValue } }
    /// The open player (title, progress, controls): 0 closed ... 1 in focus.
    var player: CGFloat { get { self[8] } set { self[8] = newValue } }
    /// The cover and waveform, open or closed: 0 on the bare notch ... 1 solid.
    var cover: CGFloat { get { self[9] } set { self[9] = newValue } }
    /// The cover's and waveform's trips from their closed places to their open ones, counted:
    /// 3.4 is 40% of the way through the fourth. Counting up means a new trip starts from the
    /// closed place without anything having to jump back.
    var trips: CGFloat { get { self[10] } set { self[10] = newValue } }

    static var zero: NotchPose { NotchPose() }
    static func + (a: NotchPose, b: NotchPose) -> NotchPose {
        var sum = a
        sum.values += b.values
        return sum
    }
    static func - (a: NotchPose, b: NotchPose) -> NotchPose {
        var difference = a
        difference.values -= b.values
        return difference
    }
    mutating func scale(by factor: Double) { values *= factor }
    var magnitudeSquared: Double { (values * values).sum() }

    /// How far through trip number `trip` the cover is, 0 ... 1.
    func progress(ofTrip trip: Int) -> CGFloat {
        min(max(trips - CGFloat(trip - 1), 0), 1)
    }

    /// Fading things in and out: nothing shows for the first and last part of the way, so what's
    /// fading is gone before the outline closes over it.
    static func opacity(_ amount: CGFloat) -> CGFloat {
        let t = min(max((amount - 0.15) / 0.7, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// The notch's one curve: a critically damped spring that lands at a set time.
///
/// - It starts at once, unlike an ease-in, and never overshoots from rest.
/// - A plain spring creeps over its last pixels; here what's left is drawn in to exactly zero
///   by `duration`, so every part arrives on the same frame.
/// - Interrupted, it keeps its place and its speed, so opening turns into closing (and back)
///   without a jolt.
struct NotchMotion: CustomAnimation {
    static let duration: TimeInterval = 0.42
    /// The spring's stiffness, in radians per second.
    static let frequency: Double = 14

    static let animation = Animation(NotchMotion())

    private struct Leg<V: VectorArithmetic>: AnimationStateKey {
        /// When this leg began, where, and how fast it was already going.
        var start: TimeInterval = 0
        var origin: V = .zero
        var velocity: V = .zero
        /// Where it was heading, for working out its place and speed when interrupted.
        var target: V?

        static var defaultValue: Leg { Leg() }
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        let leg = context.state[Leg<V>.self]
        context.state[Leg<V>.self].target = value
        let elapsed = time - leg.start
        guard elapsed < Self.duration else { return nil }
        return Self.move(from: leg.origin, velocity: leg.velocity, to: value, after: elapsed).position
    }

    func velocity<V: VectorArithmetic>(value: V, time: TimeInterval, context: AnimationContext<V>) -> V? {
        let leg = context.state[Leg<V>.self]
        return Self.move(from: leg.origin, velocity: leg.velocity, to: value, after: time - leg.start).velocity
    }

    func shouldMerge<V: VectorArithmetic>(previous: Animation, value: V, time: TimeInterval, context: inout AnimationContext<V>) -> Bool {
        let leg = context.state[Leg<V>.self]
        let now = Self.move(from: leg.origin, velocity: leg.velocity, to: leg.target ?? value, after: time - leg.start)
        context.state[Leg<V>.self] = Leg(start: time, origin: now.position, velocity: now.velocity, target: nil)
        return true
    }

    /// Position and speed `elapsed` seconds after leaving `origin` at `velocity` for `target`.
    static func move<V: VectorArithmetic>(from origin: V, velocity: V, to target: V, after elapsed: TimeInterval) -> (position: V, velocity: V) {
        let t = max(elapsed, 0)
        guard t < duration else { return (target, .zero) }

        // What's left to go is distance * a(t) - velocity * b(t): a critically damped spring...
        let decay = exp(-frequency * t)
        // ...times a taper from 1 to 0, flat at both ends.
        let u = t / duration
        let taper = 1 - u * u * (3 - 2 * u)
        let taperSpeed = -6 * u * (1 - u) / duration
        let a = (1 + frequency * t) * decay
        let aSpeed = -frequency * frequency * t * decay
        let b = t * decay
        let bSpeed = (1 - frequency * t) * decay

        let distance = target - origin
        let left = distance.scaled(by: a * taper) - velocity.scaled(by: b * taper)
        let leftSpeed = distance.scaled(by: aSpeed * taper + a * taperSpeed)
            - velocity.scaled(by: bSpeed * taper + b * taperSpeed)
        return (target - left, V.zero - leftSpeed)
    }
}

private extension VectorArithmetic {
    func scaled(by factor: Double) -> Self {
        var copy = self
        copy.scale(by: factor)
        return copy
    }
}
