//
//  NotchMotion.swift
//  DynamicNotch
//
//  The engine behind every size change of the notch and the island. `NotchPose` is everything
//  that moves, as one set of numbers; `NotchMotion` is the one curve they all move on. Opening,
//  closing and the pill growing or shrinking with the music are each just one new pose.
//

import SwiftUI

/// Everything about the notch that animates, at one instant. It moves as a single vector, so an
/// interrupted move carries on from exactly where it was.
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
    /// How open it is: the title, progress and controls come into focus, and the cover and
    /// waveform move from their closed places (0) to their open ones (1).
    var player: CGFloat { get { self[8] } set { self[8] = newValue } }
    /// The cover and waveform: 0 on the bare notch ... 1 solid.
    var cover: CGFloat { get { self[9] } set { self[9] = newValue } }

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
    ///
    /// The notch's bottom edge goes further than its sides (136 pt against 65 on a MacBook), so
    /// at the same share of the way it always had twice as far left to go, and looked late. It
    /// gets a stiffer spring, by how much further it has to go, so that all three edges close in
    /// on their final places together, point for point.
    static func move<V: VectorArithmetic>(from origin: V, velocity: V, to target: V, after elapsed: TimeInterval) -> (position: V, velocity: V) {
        var now = move(from: origin, velocity: velocity, to: target, after: elapsed, frequency: frequency)
        if let from = origin as? NotchPose, let to = target as? NotchPose, let speed = velocity as? NotchPose,
           var position = now.position as? NotchPose, var rate = now.velocity as? NotchPose {
            let bottom = move(from: Double(from.height), velocity: Double(speed.height), to: Double(to.height),
                              after: elapsed, frequency: bottomFrequency(from: from, to: to))
            position.height = bottom.position
            rate.height = bottom.velocity
            now = (position as! V, rate as! V)
        }
        return now
    }

    static func bottomFrequency(from: NotchPose, to: NotchPose) -> Double {
        let side = max(abs(to.width - from.width) / 2, 1), bottom = max(abs(to.height - from.height), 1)
        return min(max(frequency + 5.4 * log(bottom / side), frequency), 20)
    }

    private static func move<V: VectorArithmetic>(
        from origin: V, velocity: V, to target: V, after elapsed: TimeInterval, frequency: Double
    ) -> (position: V, velocity: V) {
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
