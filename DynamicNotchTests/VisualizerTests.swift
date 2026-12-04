//
//  VisualizerTests.swift
//  DynamicNotch
//
//  The full-screen visualizer: its analysis on synthetic audio, its palettes, and its
//  picture rendered offscreen (nothing is shown on screen).
//

import AppKit
import Foundation
import Metal
import Testing
@testable import DynamicNotch

@Suite("Visualizer")
struct VisualizerTests {
    static let sampleRate = 48_000.0

    /// Runs `seconds` of audio from `signal` through a fresh analyzer, calling `each` per frame.
    private func analyse(seconds: Double, _ signal: (Double) -> Float,
                         each: (VisualizerFrame) -> Void = { _ in }) throws -> VisualizerAnalyzer {
        let analyzer = try #require(VisualizerAnalyzer(sampleRate: Self.sampleRate))
        let chunk = 512
        var buffer = [Float](repeating: 0, count: chunk)
        var n = 0
        while Double(n) < seconds * Self.sampleRate {
            for i in 0 ..< chunk { buffer[i] = signal(Double(n + i) / Self.sampleRate) }
            n += chunk
            if buffer.withUnsafeBufferPointer({ analyzer.push($0) }) { each(analyzer.frame) }
        }
        return analyzer
    }

    @Test func toneLightsItsOwnBand() throws {
        let analyzer = try analyse(seconds: 1) { t in 0.5 * Float(sin(2 * .pi * 1000 * t)) }
        let bands = analyzer.frame.bands
        let loudest = try #require(bands.indices.max { bands[$0] < bands[$1] })
        // Band edges are log-spaced 32 Hz ... 16 kHz: 1 kHz sits in band ~35.
        let expected = Int(64 * log2(1000.0 / 32) / log2(16000.0 / 32))
        #expect(abs(loudest - expected) <= 1)
        #expect(bands[loudest] > 0.9)
        #expect(bands[5] < 0.2)
        #expect(bands[60] < 0.2)
    }

    @Test func silenceStaysDark() throws {
        var beats = 0
        let analyzer = try analyse(seconds: 2, { _ in 0 }) { beats = $0.beatCount }
        #expect(analyzer.frame.bands.allSatisfy { $0 == 0 })
        #expect(analyzer.frame.loudness == 0)
        #expect(beats == 0)
    }

    /// A kick every half second (120 BPM) over a steady chord.
    private static func kickTrack(gain: Float) -> (Double) -> Float {
        { t in
            let beat = t.truncatingRemainder(dividingBy: 0.5)
            let kick = Float(exp(-beat * 18) * sin(2 * .pi * (55 + 90 * exp(-beat * 30)) * beat))
            let pad = Float(0.12 * (sin(2 * .pi * 220 * t) + sin(2 * .pi * 277 * t) + sin(2 * .pi * 330 * t)))
            return gain * (0.8 * kick + pad)
        }
    }

    @Test func findsTheBeat() throws {
        var count = 0
        _ = try analyse(seconds: 8, Self.kickTrack(gain: 0.7)) { count = $0.beatCount }
        // 16 kicks; the first second or so is spent learning the track.
        #expect(count >= 12 && count <= 17)
    }

    @Test func adaptsToQuietMasters() throws {
        let loud = try analyse(seconds: 4, Self.kickTrack(gain: 0.7)).frame
        let quiet = try analyse(seconds: 4, Self.kickTrack(gain: 0.07)).frame // 20 dB down
        let loudSum = loud.bands.reduce(0, +)
        let quietSum = quiet.bands.reduce(0, +)
        #expect(quietSum > loudSum * 0.7)
    }

    // MARK: Speakers

    /// Runs stereo audio through a fresh analyzer and returns the last speaker levels.
    private func speakers(seconds: Double = 2, _ signal: (Double) -> (Float, Float)) throws -> SpeakerLevels {
        let analyzer = try #require(VisualizerAnalyzer(sampleRate: Self.sampleRate))
        let chunk = 512
        var left = [Float](repeating: 0, count: chunk)
        var right = [Float](repeating: 0, count: chunk)
        var n = 0
        while Double(n) < seconds * Self.sampleRate {
            for i in 0 ..< chunk { (left[i], right[i]) = signal(Double(n + i) / Self.sampleRate) }
            n += chunk
            left.withUnsafeBufferPointer { l in right.withUnsafeBufferPointer { r in _ = analyzer.push(left: l, right: r) } }
        }
        return analyzer.frame.speakers
    }

    private static func tone(_ hz: Double, _ t: Double, _ amplitude: Float = 0.5) -> Float {
        amplitude * Float(sin(2 * .pi * hz * t))
    }

    @Test func leftOnlyLightsLeft() throws {
        let s = try speakers { t in (Self.tone(1000, t), 0) }
        #expect(s.left > 0.8 && s.right < 0.1)
        #expect(s.frontLeft > 0.8 && s.frontRight < 0.1)
        // Panned hard, it stays in front.
        #expect(s.centre < 0.1 && s.surroundLeft < 0.1 && s.surroundRight < 0.1)
    }

    /// The same sound in both channels is the middle of the mix: the centre's, as a receiver
    /// upmixing stereo would play it.
    @Test func sameInBothGoesToTheCentre() throws {
        let s = try speakers { t in let v = Self.tone(1000, t); return (v, v) }
        #expect(s.centre > 0.8)
        #expect(s.frontLeft < 0.1 && s.frontRight < 0.1 && s.sub < 0.1)
        #expect(s.surroundLeft < 0.1 && s.surroundRight < 0.1)
        // 2.0 and 2.1 still play it on both sides.
        #expect(s.left > 0.8 && s.rightMain > 0.8)
    }

    /// Different sounds on each side (a wide stereo mix) stay in their own fronts.
    @Test func eachSideGoesToItsFront() throws {
        let s = try speakers { t in (Self.tone(900, t), Self.tone(1400, t)) }
        #expect(s.frontLeft > 0.8 && s.frontRight > 0.8)
        #expect(s.centre < 0.1, "C \(s.centre)")
    }

    @Test func lowsGoToTheSub() throws {
        let s = try speakers { t in let v = Self.tone(25, t); return (v, v) }
        #expect(s.sub > 0.8)
        #expect(s.leftMain < 0.1 && s.rightMain < 0.1, "mains \(s.leftMain)")
        #expect(s.frontLeft < 0.1 && s.centre < 0.1)
        #expect(s.left > 0.8)
    }

    /// The sub is low-passed at 50 Hz and the centre crosses over at 60 (24 dB/octave): a
    /// 120 Hz note is the centre's, a 25 Hz one the sub's.
    @Test func subCrossesOverAt50Hz() throws {
        let above = try speakers { t in let v = Self.tone(120, t); return (v, v) }
        #expect(above.centre > 0.8 && above.sub < 0.2, "C \(above.centre), sub \(above.sub)")
        let below = try speakers { t in let v = Self.tone(25, t); return (v, v) }
        #expect(below.sub > 0.8 && below.centre < 0.2, "sub \(below.sub), C \(below.centre)")
    }

    /// The fronts cross over at 40 Hz, so they still play a 50 Hz bass line panned to them.
    @Test func frontsReachDownTo40Hz() throws {
        let s = try speakers { t in (Self.tone(50, t), 0) }
        #expect(s.frontLeft > 0.6, "FL \(s.frontLeft)")
        #expect(s.frontRight < 0.1)
    }

    @Test func ambienceGoesToTheSurrounds() throws {
        let s = try speakers { t in let v = Self.tone(1000, t); return (v, -v) }
        #expect(s.surroundLeft > 0.8 && s.surroundRight > 0.8)
        #expect(s.frontLeft < 0.1 && s.centre < 0.1)
    }

    /// A full mix: each speaker gets its part.
    @Test func mixSplitsAcrossSpeakers() throws {
        let s = try speakers(seconds: 3) { t in
            let low = Self.tone(30, t, 0.4), vocal = Self.tone(700, t, 0.2)
            let guitar = Self.tone(900, t, 0.1), keys = Self.tone(1100, t, 0.1)
            let room = Self.tone(1300, t, 0.05)
            return (low + vocal + guitar + room, low + vocal + keys - room)
        }
        for (name, level) in [("sub", s.sub), ("FL", s.frontLeft), ("FR", s.frontRight), ("C", s.centre),
                              ("SL", s.surroundLeft), ("SR", s.surroundRight)] {
            #expect(level > 0.3, "\(name) = \(level)")
        }
    }

    /// Every speaker level from a run, one per analysis.
    private func speakerTrace(seconds: Double, _ signal: (Double) -> (Float, Float)) throws -> [SpeakerLevels] {
        let analyzer = try #require(VisualizerAnalyzer(sampleRate: Self.sampleRate))
        let chunk = 512
        var left = [Float](repeating: 0, count: chunk), right = left
        var trace: [SpeakerLevels] = []
        var n = 0
        while Double(n) < seconds * Self.sampleRate {
            for i in 0 ..< chunk { (left[i], right[i]) = signal(Double(n + i) / Self.sampleRate) }
            n += chunk
            let produced = left.withUnsafeBufferPointer { l in right.withUnsafeBufferPointer { r in analyzer.push(left: l, right: r) } }
            if produced { trace.append(analyzer.frame.speakers) }
        }
        return trace
    }

    /// Track 7's kick: the pitch drops from 120 Hz to 45, two a second.
    private static func lowKick(_ t: Double) -> Float {
        let beat = t.truncatingRemainder(dividingBy: 0.5)
        return 0.7 * Float(sin(2 * .pi * (45 * beat + 2.5 * (1 - exp(-30 * beat)))) * exp(-beat * 9))
    }

    @Test func subHitsOnEveryKick() throws {
        let trace = try speakerTrace(seconds: 8) { t in let v = Self.lowKick(t); return (v, v) }
        let hits = Int(trace.last!.hitCount[SpeakerLevels.Speaker.sub])
        // 16 kicks at 120 BPM.
        #expect(hits >= 14 && hits <= 17, "\(hits) hits")
    }

    /// A loud master that only moves 6 dB (a pumping 1 kHz tone) still swings the pulse.
    @Test func loudMasterStillSwings() throws {
        let trace = try speakerTrace(seconds: 6) { t in
            let gain = Float(pow(10, (-3 * (1 + sin(2 * .pi * 2 * t))) / 20)) // 0 to -6 dB, twice a second
            let v = Self.tone(1000, t, 0.5 * gain)
            return (v, v)
        }
        let late = trace.suffix(150).map(\.centre)
        #expect(late.max()! - late.min()! > 0.6, "swing \(late.max()! - late.min()!)")
    }

    // The cases the speaker test tracks showed leaking, played on the real system.

    /// The test tracks' envelope: a 4 ms attack, then an exponential decay, `every` seconds.
    private static func pulse(_ t: Double, every: Double, decay: Double) -> Float {
        let phase = t.truncatingRemainder(dividingBy: every)
        return Float(exp(-phase / decay) * min(1, phase / 0.004))
    }

    /// 25 Hz bursts (track 5): the sub's alone; each burst's onset mustn't flash the centre.
    @Test func lowBurstsStayInTheSub() throws {
        let trace = try speakerTrace(seconds: 6) { t in
            let v = Self.tone(25, t, 0.63) * Self.pulse(t, every: 1, decay: 0.45)
            return (v, v)
        }
        let late = trace.suffix(300)
        #expect(late.map(\.sub).max()! > 0.8)
        #expect(late.map(\.centre).max()! < 0.25, "C up to \(late.map(\.centre).max()!)")
        #expect(late.map(\.sub21).max()! > 0.8 && late.map(\.leftMain).max()! < 0.25)
    }

    /// 50 Hz on the left only (track 6): the left front's; the sub only gets its leftover
    /// below the fronts' 40 Hz crossover, so it stays dim, and the centre dark.
    @Test func lowPannedLeftStaysInTheFront() throws {
        let s = try speakers { t in (Self.tone(50, t), 0) }
        #expect(s.frontLeft > 0.6, "FL \(s.frontLeft)")
        #expect(s.sub < 0.3, "sub \(s.sub)")
        #expect(s.centre < 0.1, "C \(s.centre)")
    }

    /// 68 Hz (track 7's sweep): past both sub low-passes, so the sub is dark and the centre lit.
    @Test func subIsDarkAbove60Hz() throws {
        let s = try speakers { t in let v = Self.tone(68, t); return (v, v) }
        #expect(s.sub < 0.1, "sub \(s.sub)")
        #expect(s.sub21 < 0.1, "2.1 sub \(s.sub21)")
        #expect(s.centre > 0.6, "C \(s.centre)")
    }

    /// A voice panned nearly all the way left (track 8: the right 26 dB down) is the left
    /// front's alone; 13 dB down, the right front only glows.
    @Test func nearlyPannedStaysOnItsSide() throws {
        let far = try speakers { t in let v = Self.tone(1000, t); return (v, v * 0.05) }
        #expect(far.frontLeft > 0.8)
        #expect(far.centre < 0.1 && far.frontRight < 0.1, "C \(far.centre), FR \(far.frontRight)")
        #expect(far.right < 0.1, "2.0 R \(far.right)")
        let near = try speakers { t in let v = Self.tone(1000, t); return (v, v * 0.22) }
        #expect(near.frontLeft > 0.8)
        #expect(near.frontRight < 0.3 && near.centre < 0.1, "FR \(near.frontRight), C \(near.centre)")
    }

    @Test func silenceLightsNoSpeaker() throws {
        let s = try speakers { _ in (0, 0) }
        #expect([s.left, s.right, s.centre, s.sub, s.surroundLeft, s.surroundRight].allSatisfy { $0 == 0 })
    }

    // MARK: Palette

    private static func image(_ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx)
        return ctx.makeImage()!
    }

    @Test func navyAndGoldCover() {
        let cover = Self.image { ctx in
            ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.12, blue: 0.27, alpha: 1)) // navy
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.68, blue: 0.35, alpha: 1)) // gold
            ctx.fill(CGRect(x: 8, y: 26, width: 48, height: 12))
        }
        let palette = ArtPalette.make(from: cover)
        #expect(palette.accents.count == 4)
        // A dark blue field...
        #expect(palette.background.z > palette.background.x)
        #expect(palette.background.max() < 0.2)
        // ...with gold light first.
        let gold = palette.accents[0]
        #expect(gold.x > gold.z && gold.y > gold.z)
    }

    /// Thin blue line art on a white cover (like a sketch): blue must lead, not grey.
    private static let lineArtCover = image { ctx in
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        ctx.setStrokeColor(CGColor(srgbRed: 0.1, green: 0.15, blue: 0.95, alpha: 1))
        ctx.setLineWidth(0.8)
        for i in 0 ..< 6 {
            ctx.move(to: CGPoint(x: 18 + i * 4, y: 10))
            ctx.addLine(to: CGPoint(x: 30 + i * 2, y: 54))
        }
        ctx.strokePath()
    }

    @Test func lineArtOnWhite() {
        let palette = ArtPalette.make(from: Self.lineArtCover)
        // A dark blue backdrop, not grey...
        let bg = ArtPalette.hsb(palette.background)
        #expect(bg.y > 0.5 && bg.x > 0.55 && bg.x < 0.75)
        #expect(bg.z < 0.2)
        // ...lit in blue, with the cover's white as a highlight.
        let lead = palette.accents[0]
        #expect(lead.z > lead.x + 0.3)
        #expect(palette.accents.contains { $0.min() > 0.9 })
    }

    @Test func greyCoverStaysGrey() {
        let cover = Self.image { ctx in
            for i in 0 ..< 8 {
                ctx.setFillColor(CGColor(gray: CGFloat(i) / 8, alpha: 1))
                ctx.fill(CGRect(x: i * 8, y: 0, width: 8, height: 64))
            }
        }
        let palette = ArtPalette.make(from: cover)
        for accent in palette.accents {
            #expect(accent.max() - accent.min() < 0.02)
        }
    }

    // MARK: Rendering

    static let navyGoldCover = image { ctx in
        ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.12, blue: 0.27, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.68, blue: 0.35, alpha: 1))
        ctx.fill(CGRect(x: 8, y: 26, width: 48, height: 12))
    }

    /// A yellow cover however it's stored: CMYK (print artwork), BGRA (little-endian) or RGBA.
    private static func yellowCover(_ storage: String) -> CGImage {
        let side = 64
        let ctx: CGContext
        switch storage {
        case "CMYK":
            ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceCMYK(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.setFillColor(CGColor(genericCMYKCyan: 0, magenta: 0.1, yellow: 1, black: 0, alpha: 1))
        case "BGRA":
            ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.85, blue: 0.1, alpha: 1))
        default:
            ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.85, blue: 0.1, alpha: 1))
        }
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage()!
    }

    /// The cover in the middle of the screen keeps its real colours.
    @Test(arguments: ["CMYK", "BGRA", "RGBA"])
    func coverKeepsItsColours(_ storage: String) throws {
        let renderer = try #require(VisualizerRenderer(device: MTLCreateSystemDefaultDevice()))
        renderer.speakerLayout = .off
        let image = try #require(renderer.renderOffscreen(width: 400, height: 300, seconds: 1.5,
                                                          artwork: Self.yellowCover(storage)) { _, _ in })
        let centre = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 200, y: 150)?.usingColorSpace(.sRGB))
        #expect(centre.redComponent > 0.75 && centre.greenComponent > 0.6, "\(storage): \(centre)")
        #expect(centre.blueComponent < 0.35, "\(storage): \(centre)")
    }

    /// A stereo mix: the kick in the middle, a hi-hat-like burst on the left, a vocal-like
    /// tone on the right and an out-of-phase pad for the surrounds.
    private static func stereoMix(_ t: Double) -> (Float, Float) {
        let kick = kickTrack(gain: 0.6)(t)
        let eighth = t.truncatingRemainder(dividingBy: 0.25)
        let hat = Float(exp(-eighth * 40)) * tone(6000, t, 0.25)
        let vocal = tone(660, t, 0.2) * Float(0.6 + 0.4 * sin(t * 3))
        let pad = tone(440, t, 0.08)
        return (kick + hat + pad, kick + vocal - pad)
    }

    @Test(arguments: ["NavyGold", "LineArt", "Stereo", "TwoOne", "FiveOne"])
    func flowRenders(_ name: String) throws {
        let renderer = try #require(VisualizerRenderer(device: MTLCreateSystemDefaultDevice()))
        let cover = name == "LineArt" ? Self.lineArtCover : Self.navyGoldCover
        renderer.speakerLayout = ["Stereo": .stereo, "TwoOne": .twoOne, "FiveOne": .fiveOne][name] ?? .off
        let analyzer = try #require(VisualizerAnalyzer(sampleRate: Self.sampleRate))
        var n = 0
        var left = [Float](repeating: 0, count: 800) // one 60 fps frame of audio
        var right = [Float](repeating: 0, count: 800)
        let image = try #require(renderer.renderOffscreen(width: 960, height: 600, seconds: 3, artwork: cover) { time, frame in
            for i in 0 ..< left.count { (left[i], right[i]) = Self.stereoMix(Double(n + i) / Self.sampleRate) }
            n += left.count
            left.withUnsafeBufferPointer { l in right.withUnsafeBufferPointer { r in _ = analyzer.push(left: l, right: r) } }
            frame = analyzer.frame
        })

        // Lit and varied: not a blank or flat screen.
        let rep = NSBitmapImageRep(cgImage: image)
        var lumas: [Double] = []
        for y in stride(from: 0, to: image.height, by: 20) {
            for x in stride(from: 0, to: image.width, by: 20) {
                let c = rep.colorAt(x: x, y: y)!
                lumas.append(0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent)
            }
        }
        let mean = lumas.reduce(0, +) / Double(lumas.count)
        let spread = sqrt(lumas.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(lumas.count))
        #expect(mean > 0.03)
        #expect(spread > 0.02)

        // VISUALIZER_SNAPSHOT=1 (TEST_RUNNER_VISUALIZER_SNAPSHOT=1 with xcodebuild) prints the
        // frame as base64 JPEG, since the sandboxed test host can't write outside its container.
        if ProcessInfo.processInfo.environment["VISUALIZER_SNAPSHOT"] == "1",
           let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
            // In short lines: the test log cuts long ones.
            let text = jpeg.base64EncodedString()
            var start = text.startIndex
            while start < text.endIndex {
                let end = text.index(start, offsetBy: 800, limitedBy: text.endIndex) ?? text.endIndex
                print("SNAPSHOT \(name) \(text[start ..< end])")
                start = end
            }
        }
    }
}

@Suite("Visualizer AirPods delay")
struct VisualizerDelayTests {
    private func frame(_ loudness: Float) -> VisualizerFrame {
        var f = VisualizerFrame()
        f.loudness = loudness
        return f
    }

    @Test func withoutDelayShowsTheLatest() {
        let audio = VisualizerAudio()
        for k in 0 ..< 20 { audio.record(frame(Float(k)), at: 100 + Double(k) * 0.01) }
        var out = VisualizerFrame()
        let age = audio.read(into: &out, now: 100.2)
        #expect(out.loudness == 19)
        #expect(abs(age - 0.01) < 1e-6)
    }

    @Test func delayShowsTheFrameFromThatLongAgo() {
        let audio = VisualizerAudio()
        audio.delay = 0.15
        for k in 0 ..< 40 { audio.record(frame(Float(k)), at: 100 + Double(k) * 0.01) }
        var out = VisualizerFrame()
        // Now 100.40: due 100.25, frame 25.
        let age = audio.read(into: &out, now: 100.40)
        #expect(out.loudness == 25)
        #expect(age < 0.011)
    }

    @Test func delayJustStartedWaitsForAudio() {
        let audio = VisualizerAudio()
        audio.delay = 0.2
        audio.record(frame(1), at: 100)
        var out = VisualizerFrame()
        #expect(audio.read(into: &out, now: 100.05) == .infinity)
    }

    @Test func longestDelayFitsTheHistoryAt96kHz() {
        let audio = VisualizerAudio()
        audio.delay = 1
        #expect(audio.delay == VisualizerAudio.maxDelay)
        let hop = 512.0 / 96000
        let count = 200
        for k in 0 ..< count { audio.record(frame(Float(k)), at: 100 + Double(k) * hop) }
        var out = VisualizerFrame()
        let age = audio.read(into: &out, now: 100 + Double(count - 1) * hop)
        #expect(age < hop + 1e-6)
    }
}
