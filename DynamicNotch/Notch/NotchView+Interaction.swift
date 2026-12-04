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
        withAnimation(animationSpring) {
            vm.open()
        }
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
            withAnimation(animationSpring) {
                isHovering = true
            }
            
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
                withAnimation(animationSpring) {
                    self.isHovering = false
                }
                if self.vm.notchState == .open {
                    self.vm.close()
                }
            }
        }
    }

    // MARK: - Gestures

    func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            tapHaptic()
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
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
        guard vm.notchState == .open else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            gestureProgress = .zero
            vm.close()
            tapHaptic()
        }
    }
}
