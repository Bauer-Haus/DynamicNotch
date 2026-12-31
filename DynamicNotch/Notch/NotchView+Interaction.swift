//
//  NotchView+Interaction.swift
//  DynamicNotch
//
//  Hover to open, leave to close, and two-finger swipes: down opens, up closes, sideways
//  changes track.
//

import Defaults
import SwiftUI

extension NotchView {
    func doOpen() {
        gestureProgress = .zero
        vm.open()
    }

    // MARK: - Clicks

    /// A click opens the closed notch when the button comes up over it, like any button. A tap
    /// gesture gave up as soon as the pointer moved 5 pt, so quick clicks were often lost.
    func pressBegan() {
        if pressBeganClosed == nil { pressBeganClosed = vm.notchState == .closed }
    }

    func pressEnded(at location: CGPoint, in size: CGSize) {
        let beganClosed = pressBeganClosed ?? (vm.notchState == .closed)
        pressBeganClosed = nil
        // Not after dragging the open notch shut, which ends over the closed one.
        guard beganClosed, vm.notchState == .closed,
              Self.isClick(endingAt: location, in: size) else { return }
        doOpen()
    }

    /// Over the notch, or only just off it.
    nonisolated static func isClick(endingAt location: CGPoint, in size: CGSize) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: -10, dy: -10).contains(location)
    }

    /// A tap on the trackpad, if haptics are on.
    private func tapHaptic() {
        if Defaults[.enableHaptics] { haptics.toggle() }
    }

    // MARK: - Hover

    func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()
        
        if hovering {
            isHovering = true
            
            if vm.notchState == .closed { tapHaptic() }
            
            guard vm.notchState == .closed,
                  Defaults[.openNotchOnHover] else { return }
            
            hoverTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled,
                      self.vm.notchState == .closed,
                      self.isHovering else { return }
                self.doOpen()
            }
        } else {
            hoverTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                self.isHovering = false
                if self.vm.notchState == .open {
                    self.vm.close()
                }
            }
        }
    }

    // MARK: - Gestures

    func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        if phase == .ended {
            gestureProgress = .zero
            return
        }
        guard vm.notchState == .closed else { return }

        gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20

        if translation > Defaults[.gestureSensitivity] {
            tapHaptic()
            gestureProgress = .zero
            doOpen()
        }
    }

    /// Swipe left for the next track, right for the previous one, while the notch is open.
    func handleMediaSwipe(translation: CGFloat, phase: NSEvent.Phase, next: Bool) {
        guard vm.notchState == .open else { return }
        if phase == .ended {
            mediaSwipeHandled = false
            return
        }
        // Half the open/close distance: sideways swipes are shorter than vertical ones.
        guard !mediaSwipeHandled, translation > Defaults[.gestureSensitivity] / 2 else { return }
        mediaSwipeHandled = true
        if next {
            musicManager.nextTrack()
        } else {
            musicManager.previousTrack()
        }
        tapHaptic()
    }

    func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        if phase == .ended {
            gestureProgress = .zero
            // A trackpad swipe reports how far it went as it ends; a drag has nothing left to say.
            guard translation > 0 else { return }
        }
        guard vm.notchState == .open else { return }

        if phase != .ended {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if translation > Defaults[.gestureSensitivity] {
            isHovering = false
            gestureProgress = .zero
            vm.close()
            tapHaptic()
        }
    }
}
