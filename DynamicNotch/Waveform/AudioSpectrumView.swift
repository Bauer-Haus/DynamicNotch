//
//  AudioSpectrumView.swift
//  DynamicNotch
//
//  Draws the waveform bars. The bars follow the real audio of the now-playing app; if no
//  audio arrives (permission denied) they use a simple animation instead.
//

import Accelerate
import AppKit
import AudioToolbox
import Cocoa
import CoreAudio
import SwiftUI

class AudioSpectrum: NSView {
    private var barLayers: [CALayer] = []
    /// Level of each bar, 0 (a dot) ... 1 (full height).
    private var levels: [CGFloat] = []
    private var targets: [CGFloat] = []
    private var isPlaying: Bool = false
    private var animationTimer: Timer?
    private var lastRandomTick: CFAbsoluteTime = 0
    private var lastRetry: CFAbsoluteTime = 0
    private var lastTick: CFAbsoluteTime = 0
    private var holdsMonitor = false
    /// When the bars started waiting for live audio, and whether any has arrived since.
    private var waitingSince: CFAbsoluteTime = 0
    private var heardLive = false
    /// Held still in `restingShape` instead of following the audio.
    private var isResting = false
    /// Spread the bars across the full width instead of sizing them from the height alone.
    /// Apple's closed island waveform is wider than it is tall (~16 x 12 pt): same bar to gap
    /// proportions as the iPhone, but on a pitch of ~0.24 of the height, not 0.167.
    var fillsWidth = false {
        didSet { if fillsWidth != oldValue { applyLevels() } }
    }

    /// Apple's closed MacBook island holds its bars still in this shape while music plays, and
    /// only lets them move while the pointer is over it (measured from two screenshots: six
    /// bars in a diamond, the same in both).
    static let restingShape: [CGFloat] = [0.3, 0.65, 1, 1, 0.65, 0.3]
    /// The glide into and out of the resting shape.
    static let restingGlide: TimeInterval = 0.2

    // Proportions and timing measured from the iPhone Dynamic Island (120 fps capture):
    // bars are 0.106 of the max height wide on a 0.167 pitch, rest as round dots and
    // redraw at 30 Hz, and so do we.
    private static let widthRatio: CGFloat = 0.106
    private static let pitchRatio: CGFloat = 0.167
    private static let updateInterval: TimeInterval = 1.0 / 30.0
    /// Glide speed for the random fallback animation (fraction of range per update),
    /// tuned at 60 Hz and scaled so it moves at the same speed at any frame rate.
    private static let maxStep: CGFloat = 0.105 * CGFloat(updateInterval * 60)
    private static let randomInterval: TimeInterval = 0.3
    /// Starting the tap (and waking Bluetooth output) takes a moment, longest for the first
    /// song of the day. Rest as dots meanwhile; only fall back to the random animation if no
    /// audio has arrived by then (permission denied).
    static let randomFallbackDelay: TimeInterval = 3
    /// Smoothing time constants for live levels, fitted with the analysis to iPhone screen
    /// recordings (bursts of 10 to 640 ms and on/off trains of 2 to 16 Hz): the bars rise a
    /// little slower than they fall. The iPhone also shows its bars ~78 ms after the sound,
    /// ~60 ms through its own speaker; that delay is deliberately not copied.
    static let riseTime: Double = 0.064
    static let fallTime: Double = 0.030

    var bundleID: String? {
        didSet {
            if bundleID != oldValue { AudioLevelMonitor.shared.setTarget(bundleID: bundleID) }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupBars()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        setupBars()
    }

    deinit {
        animationTimer?.invalidate()
        if holdsMonitor { AudioLevelMonitor.shared.release() }
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    private var occlusionObserver: Any?
    private var screenObserver: Any?

    /// Only animate (and keep the audio tap running) while the notch is actually on screen:
    /// not while the display sleeps, another user is logged in or another space covers it.
    /// When the notch is open or hidden for full screen, SwiftUI removes this view from the
    /// window, which stops it the same way.
    private var isVisible: Bool {
        guard let window, window.occlusionState.contains(.visible) else { return false }
        return ScreenActivity.shared.isActive && !isHiddenOrHasHiddenAncestor
            && bounds.width > 0 && bounds.height > 0
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        if let window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateRunning() }
            }
        }
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: ScreenActivity.didChange, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateRunning() }
            }
        }
        updateRunning()
    }

    override func viewDidHide() {
        super.viewDidHide()
        updateRunning()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updateRunning()
    }

    private func updateRunning() {
        if isPlaying && isVisible && !isResting {
            startAnimating()
            return
        }
        if animationTimer != nil || holdsMonitor { stopAnimating() }
        // Playing but resting: the still shape. Paused: dots.
        let still = isPlaying && isResting ? Self.restingLevels(count: levels.count) : levels.map { _ in 0 }
        if still != levels {
            levels = still
            targets = still
            applyLevels(animated: true)
        }
    }

    /// Bar pitch: from the height (the iPhone's proportions), or with `fillsWidth` whatever
    /// spreads the bars edge to edge across `width`.
    static func pitch(width: CGFloat, height: CGFloat, count: Int, fillsWidth: Bool) -> CGFloat {
        let fromHeight = height * pitchRatio
        guard fillsWidth, count > 1 else { return fromHeight }
        return width / (CGFloat(count - 1) + widthRatio / pitchRatio)
    }

    /// `restingShape` for this many bars (stretched to fit if there are ever more or fewer).
    static func restingLevels(count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        if count == restingShape.count { return restingShape }
        return (0 ..< count).map { i in
            let position = count == 1 ? 0.5 : CGFloat(i) / CGFloat(count - 1)
            let index = Int((position * CGFloat(restingShape.count - 1)).rounded())
            return restingShape[index]
        }
    }

    private func setupBars() {
        for _ in 0 ..< AudioLevelMonitor.bandCount {
            let bar = CALayer()
            bar.backgroundColor = NSColor.white.cgColor
            barLayers.append(bar)
            levels.append(0)
            targets.append(0)
            layer?.addSublayer(bar)
        }
    }

    override func layout() {
        super.layout()
        applyLevels()
        // Collapsing to zero size (notch shrinking away) stops it; growing back restarts it.
        updateRunning()
    }

    /// Bars are centred and grow up and down from the middle, keeping their rounded
    /// ends (bounds change, not a scale transform). Size follows the view height.
    private func applyLevels(animated: Bool = false) {
        let maxHeight = bounds.height
        let count = CGFloat(barLayers.count)
        let pitch = Self.pitch(width: bounds.width, height: maxHeight, count: Int(count), fillsWidth: fillsWidth)
        let barWidth = max(1, pitch * Self.widthRatio / Self.pitchRatio)
        let totalWidth = (count - 1) * pitch + barWidth
        let originX = (bounds.width - totalWidth) / 2
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(Self.restingGlide)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        for (i, bar) in barLayers.enumerated() {
            let h = barWidth + (maxHeight - barWidth) * levels[i]
            bar.cornerRadius = barWidth / 2
            bar.frame = CGRect(
                x: originX + CGFloat(i) * pitch,
                y: (maxHeight - h) / 2,
                width: barWidth,
                height: h)
        }
        CATransaction.commit()
    }

    private func startAnimating() {
        guard animationTimer == nil else { return }
        if !holdsMonitor {
            holdsMonitor = true
            AudioLevelMonitor.shared.retain()
        }
        let timer = Timer(timeInterval: Self.updateInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
        waitingSince = CFAbsoluteTimeGetCurrent()
        heardLive = false
        // Draw the current levels now rather than one tick (33 ms) later: when the notch opens
        // or closes, the new waveform would otherwise show a frame or two of dots.
        tick()
    }

    private func stopAnimating() {
        animationTimer?.invalidate()
        animationTimer = nil
        if holdsMonitor {
            holdsMonitor = false
            AudioLevelMonitor.shared.release()
        }
        for i in levels.indices {
            levels[i] = 0
            targets[i] = 0
        }
        applyLevels()
    }

    private func tick() {
        let now = CFAbsoluteTimeGetCurrent()
        let (live, isLive) = AudioLevelMonitor.shared.snapshot()

        if isLive {
            // The first live frame after starting puts the bars straight at their measured
            // heights (they were resting as dots); after that they glide as usual.
            let snap = !heardLive
            heardLive = true
            // Exponential smoothing, the same up and down: bars glide like the iPhone's
            // instead of twitching between analyses (~50 ms to half height on a hit).
            let dt = min(0.1, max(0, now - lastTick))
            for i in levels.indices where i < live.count {
                levels[i] = snap ? CGFloat(live[i]) : Self.smoothed(levels[i], toward: CGFloat(live[i]), dt: dt)
                targets[i] = levels[i]
            }
            lastTick = now
            applyLevels()
            return
        } else {
            if Self.restsAsDots(heardLive: heardLive, waitingFor: now - waitingSince) {
                // Starting up, or a brief gap (track change, tap reconnecting): rest as dots.
                for i in targets.indices { targets[i] = 0 }
            } else if now - lastRandomTick >= Self.randomInterval {
                // No audio at all (permission denied): the original random animation.
                lastRandomTick = now
                for i in targets.indices { targets[i] = .random(in: 0.2 ... 1) }
            }
            if now - lastRetry >= 1 {
                lastRetry = now
                AudioLevelMonitor.shared.ensureRunning()
            }
        }

        for i in levels.indices {
            levels[i] += max(-Self.maxStep, min(Self.maxStep, targets[i] - levels[i]))
        }
        applyLevels()
    }

    /// One frame of exponential smoothing towards `target` after `dt` seconds.
    static func smoothed(_ level: CGFloat, toward target: CGFloat, dt: Double) -> CGFloat {
        let time = target > level ? riseTime : fallTime
        return level + (target - level) * (1 - CGFloat(exp(-dt / time)))
    }

    /// While live audio is starting (or after it has been heard) the bars rest as dots;
    /// the random animation is only for audio that never arrives (permission denied).
    static func restsAsDots(heardLive: Bool, waitingFor elapsed: TimeInterval) -> Bool {
        heardLive || elapsed < randomFallbackDelay
    }

    /// Hold the bars still (the closed island while not hovered) or let them follow the audio.
    func setResting(_ resting: Bool) {
        guard resting != isResting else { return }
        isResting = resting
        updateRunning()
    }

    func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        AudioLevelMonitor.log.notice("Waveform told music is \(playing ? "playing" : "paused", privacy: .public)")
        updateRunning()
    }
}

struct AudioSpectrumView: NSViewRepresentable {
    @Binding var isPlaying: Bool
    var bundleID: String? = nil
    /// Hold the bars still in Apple's resting shape instead of following the audio.
    var isResting: Bool = false
    /// Spread the bars across the full width (the closed island).
    var fillsWidth: Bool = false

    func makeNSView(context: Context) -> AudioSpectrum {
        let spectrum = AudioSpectrum()
        spectrum.fillsWidth = fillsWidth
        spectrum.bundleID = bundleID
        spectrum.setResting(isResting)
        spectrum.setPlaying(isPlaying)
        return spectrum
    }

    func updateNSView(_ nsView: AudioSpectrum, context: Context) {
        nsView.bundleID = bundleID
        nsView.fillsWidth = fillsWidth
        nsView.setResting(isResting)
        nsView.setPlaying(isPlaying)
    }
}

#Preview {
    AudioSpectrumView(isPlaying: .constant(true))
        .frame(width: 22, height: 20)
        .padding()
}
