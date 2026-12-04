//
//  VisualizerAudio.swift
//  DynamicNotch
//
//  Feeds the now-playing app's audio (from the waveform's tap) to the visualizer's
//  analysis, and hands the latest frame to the renderer.
//

import Foundation
import os

/// Shares the waveform's audio tap: while the visualizer is open it holds the tap and
/// receives every buffer, analysed on the audio queue. The renderer reads the latest frame,
/// or with `delay` set (AirPods), the one from that long ago, so the light matches what you
/// hear rather than what the app has just played.
final class VisualizerAudio {
    static let shared = VisualizerAudio()

    /// Frames kept for the delay: one per 512-sample hop, so ~680 ms at 48 kHz.
    static let historyCount = 64
    /// The longest delay offered (the history must cover it at 96 kHz too).
    static let maxDelay: TimeInterval = 0.3

    private let lock = NSLock()
    // Audio queue only.
    private var analyzer: VisualizerAnalyzer?
    // Under `lock`: a ring of recent frames, newest at `newest`.
    private var history = [VisualizerFrame](repeating: VisualizerFrame(), count: historyCount)
    private var historyTimes = [CFAbsoluteTime](repeating: 0, count: historyCount)
    private var newest = -1
    private var _delay: TimeInterval = 0
    private var running = false

    /// Speaker logging for checking the pulses against test audio: while on (the
    /// visualizer's hidden L key), every 0.2 s the log gets each channel's input level and
    /// every speaker's loudest level and hits in that time. Audio queue only, but
    /// `_logging` (the switch) is under `lock`.
    private static let log = os.Logger.app("visualizerSpeakers")
    private var _logging = false
    private var logging = false
    private var logStart: CFAbsoluteTime = 0
    private var logPeaks = [Float](repeating: 0, count: 11)
    private var logInput = (left: Float(0), right: Float(0))
    private var logHits = SIMD16<Int32>(repeating: 0)
    private var logLast: CFAbsoluteTime = 0

    /// How far behind the tap the visualizer runs (0...maxDelay seconds).
    var delay: TimeInterval {
        get { lock.lock(); defer { lock.unlock() }; return _delay }
        set { lock.lock(); _delay = min(max(newValue, 0), Self.maxDelay); lock.unlock() }
    }

    /// The app uses `shared`; tests make their own.
    init() {}

    func start(bundleID: String?) {
        lock.lock()
        let wasRunning = running
        running = true
        lock.unlock()
        guard !wasRunning else { return }
        let monitor = AudioLevelMonitor.shared
        monitor.setTarget(bundleID: bundleID)
        monitor.setSampleSink { [weak self] samples, rate in self?.consume(samples, sampleRate: rate) }
        monitor.retain()
    }

    func stop() {
        lock.lock()
        let wasRunning = running
        running = false
        newest = -1
        for i in historyTimes.indices { historyTimes[i] = 0 }
        lock.unlock()
        guard wasRunning else { return }
        AudioLevelMonitor.shared.setSampleSink(nil)
        AudioLevelMonitor.shared.release()
    }

    /// Turns the speaker log on or off; returns whether it's now on.
    @discardableResult
    func toggleSpeakerLog() -> Bool {
        lock.lock(); defer { lock.unlock() }
        _logging.toggle()
        Self.log.notice("speaker log \(self._logging ? "on" : "off", privacy: .public)")
        return _logging
    }

    /// Copies the frame to show now (the latest, or the one `delay` ago) into `frame`;
    /// returns how stale it is in seconds beyond the delay (infinite if none).
    func read(into frame: inout VisualizerFrame, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> TimeInterval {
        lock.lock(); defer { lock.unlock() }
        guard newest >= 0 else { return .infinity }
        let due = now - _delay
        // Newest first, back to the first frame made by `due`.
        for back in 0 ..< Self.historyCount {
            let i = (newest - back + Self.historyCount) % Self.historyCount
            let t = historyTimes[i]
            guard t > 0 else { break }
            if t <= due {
                Self.copy(history[i], into: &frame)
                return due - t
            }
        }
        // Nothing that old yet (the delay just started): nothing to show.
        return .infinity
    }

    /// Stores a frame as if analysed at `time` (tests).
    func record(_ frame: VisualizerFrame, at time: CFAbsoluteTime) {
        lock.lock(); defer { lock.unlock() }
        store(frame, at: time)
    }

    private func store(_ frame: VisualizerFrame, at time: CFAbsoluteTime) {
        newest = (newest + 1) % Self.historyCount
        Self.copy(frame, into: &history[newest])
        historyTimes[newest] = time
    }

    private func consume(_ samples: AudioSamples, sampleRate: Double) {
        if analyzer?.sampleRate != sampleRate { analyzer = VisualizerAnalyzer(sampleRate: sampleRate) }
        lock.lock()
        let wantsLog = _logging
        lock.unlock()
        if wantsLog != logging {
            logging = wantsLog
            logLast = 0
        }
        if logging { noteInput(samples) }
        guard let analyzer, analyzer.push(left: samples.left, right: samples.right) else { return }
        lock.lock()
        store(analyzer.frame, at: CFAbsoluteTimeGetCurrent())
        lock.unlock()
        if logging { noteFrame(analyzer.frame) }
    }

    private func noteInput(_ samples: AudioSamples) {
        var l: Float = 0, r: Float = 0
        for i in 0 ..< min(samples.left.count, samples.right.count) {
            l = max(l, abs(samples.left[i]))
            r = max(r, abs(samples.right[i]))
        }
        logInput = (max(logInput.left, l), max(logInput.right, r))
    }

    private func noteFrame(_ frame: VisualizerFrame) {
        let s = frame.speakers
        let levels = [s.left, s.right, s.leftMain, s.rightMain, s.frontLeft, s.frontRight, s.centre, s.surroundLeft, s.surroundRight, s.sub, s.sub21]
        for k in 0 ..< 11 { logPeaks[k] = max(logPeaks[k], levels[k]) }
        let now = CFAbsoluteTimeGetCurrent()
        if logLast == 0 {
            logLast = now
            logStart = now
            logHits = s.hitCount
            return
        }
        guard now - logLast >= 0.2 else { return }
        func db(_ x: Float) -> String { x > 0 ? String(format: "%4.0f", 20 * log10f(x)) : "-inf" }
        func f(_ x: Float) -> String { String(format: "%.2f", x) }
        let hits = s.hitCount &- logHits
        let p = logPeaks
        let names = ["L", "R", "L2.1", "R2.1", "FL", "FR", "C", "SL", "SR", "SUB", "SUB2.1"]
        let hitText = (0 ..< 11).filter { hits[$0] > 0 }.map { "\(names[$0])×\(hits[$0])" }.joined(separator: " ")
        let line = "t=\(String(format: "%6.1f", now - logStart)) in L\(db(logInput.left)) R\(db(logInput.right)) dB"
            + " | 2.0 L\(f(p[0])) R\(f(p[1])) | 2.1 L\(f(p[2])) R\(f(p[3])) SUB\(f(p[10]))"
            + " | 5.1 FL\(f(p[4])) FR\(f(p[5])) C\(f(p[6])) SL\(f(p[7])) SR\(f(p[8])) SUB\(f(p[9]))"
            + (hitText.isEmpty ? "" : " | hits \(hitText)")
        Self.log.notice("\(line, privacy: .public)")
        logLast = now
        logHits = s.hitCount
        logPeaks = [Float](repeating: 0, count: 11)
        logInput = (0, 0)
    }

    /// Element-wise, so neither side's arrays are reallocated.
    private static func copy(_ source: VisualizerFrame, into target: inout VisualizerFrame) {
        target.bands.withUnsafeMutableBufferPointer { t in
            source.bands.withUnsafeBufferPointer { s in t.baseAddress!.update(from: s.baseAddress!, count: min(t.count, s.count)) }
        }
        target.bass = source.bass
        target.mid = source.mid
        target.treble = source.treble
        target.loudness = source.loudness
        target.beatCount = source.beatCount
        target.beatStrength = source.beatStrength
        target.speakers = source.speakers
    }
}
