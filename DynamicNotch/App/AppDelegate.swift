//
//  AppDelegate.swift
//  DynamicNotch
//
//  Starts the app: creates a notch window per screen, follows screen and lock-screen
//  changes, shows onboarding on first launch.
//

import AVFoundation
import Combine
import Defaults
import SwiftUI

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    var windows: [String: NSWindow] = [:] // UUID -> NSWindow
    var viewModels: [String: NotchViewModel] = [:] // UUID -> NotchViewModel
    var window: NSWindow?
    let vm: NotchViewModel = .init()
    let coordinator = NotchCoordinator.shared
    private var previousLayout: ScreenLayout?
    private var onboardingWindowController: NSWindowController?
    private var lockObservers: [Any] = []
    private var settingObservers: Set<AnyCancellable> = []
    private var isScreenLocked: Bool = false

    /// The notch windows showing now: one per screen, or the one on the chosen screen.
    private var notchWindows: [NotchWindow] {
        let all = Defaults[.showOnAllDisplays] ? Array(windows.values) : [window].compactMap { $0 }
        return all.compactMap { $0 as? NotchWindow }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        lockObservers.forEach(DistributedNotificationCenter.default().removeObserver)
        lockObservers = []
        settingObservers = []
        MusicManager.shared.destroy()
        cleanupWindows()
    }

    func onScreenLocked(_ notification: Notification) {
        isScreenLocked = true
        if !Defaults[.showOnLockScreen] {
            cleanupWindows()
        } else {
            enableSkyLightOnAllWindows()
        }
    }

    func onScreenUnlocked(_ notification: Notification) {
        isScreenLocked = false
        if !Defaults[.showOnLockScreen] {
            adjustWindowPosition(changeAlpha: true)
        } else {
            disableSkyLightOnAllWindows()
        }
    }
    
    private func enableSkyLightOnAllWindows() {
        notchWindows.forEach { $0.enableSkyLight() }
    }
    
    private func disableSkyLightOnAllWindows() {
        // Delay disabling SkyLight to avoid flicker during unlock transition
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            self.notchWindows.forEach { $0.disableSkyLight() }
        }
    }

    /// Closes the notch windows of the current display mode (`shouldInvert`: of the mode
    /// just left, after "Show on every display" changed).
    private func cleanupWindows(shouldInvert: Bool = false) {
        let shouldCleanupMulti = shouldInvert ? !Defaults[.showOnAllDisplays] : Defaults[.showOnAllDisplays]
        
        if shouldCleanupMulti {
            windows.values.forEach(closeNotchWindow)
            windows.removeAll()
            viewModels.removeAll()
        } else if let window = window {
            closeNotchWindow(window)
            self.window = nil
        }
    }

    private func closeNotchWindow(_ window: NSWindow) {
        window.close()
        NotchSpaceManager.shared.notchSpace.windows.remove(window)
    }

    private func createNotchWindow(for screen: NSScreen, with viewModel: NotchViewModel) -> NSWindow {
        let rect = NSRect(x: 0, y: 0, width: windowSize.width, height: windowSize.height)
        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow]
        
        let window = NotchWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        
        // Enable SkyLight only when screen is locked
        if isScreenLocked {
            window.enableSkyLight()
        } else {
            window.disableSkyLight()
        }

        window.contentView = NSHostingView(
            rootView: NotchView()
                .environmentObject(viewModel)
        )

        window.orderFrontRegardless()
        NotchSpaceManager.shared.notchSpace.windows.insert(window)

        return window
    }

    private func positionWindow(_ window: NSWindow, on screen: NSScreen, changeAlpha: Bool = false) {
        if changeAlpha {
            window.alphaValue = 0
        }

        let screenFrame = screen.frame
        var offsetX: CGFloat = 0
        #if DEBUG
        // `-debugIslandOffsetX -400`: slide the window sideways, clear of the camera notch.
        offsetX = CGFloat(UserDefaults.standard.double(forKey: "debugIslandOffsetX"))
        #endif
        window.setFrameOrigin(
            NSPoint(
                x: screenFrame.origin.x + (screenFrame.width / 2) - window.frame.width / 2 + offsetX,
                y: screenFrame.origin.y + screenFrame.height - window.frame.height
            ))
        window.alphaValue = 1
    }

    /// Only one copy may draw the notch, or a stale one sits on top of the working one.
    /// A new launch (a fresh build, a new export) tells older copies to quit, and quits
    /// itself if a newer copy announces itself later.
    static let takeOverNotification = Notification.Name("DynamicNotch.takeOver")

    private func takeOverFromOtherCopies() {
        let ownPID = String(ProcessInfo.processInfo.processIdentifier)
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: Self.takeOverNotification, object: nil, queue: .main) { note in
            guard let sender = note.object as? String, sender != ownPID else { return }
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        center.postNotificationName(Self.takeOverNotification, object: ownPID, userInfo: nil, deliverImmediately: true)

        // Copies from before this existed don't listen; ask them to quit directly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let bundleID = Bundle.main.bundleIdentifier else { return }
            let me = NSRunningApplication.current
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where app != me {
                app.terminate()
            }
        }
    }

    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests run inside the app; they only need the code, not the notch windows.
        if Self.isRunningTests { return }

        // Get Core Audio ready while the player is first asked what's playing, so the
        // waveform can start straight away if music is already on.
        AudioLevelMonitor.shared.prepare()

        AppUpdater.shared.start()

        takeOverFromOtherCopies()

        // Start tracking display sleep now, so it's known even if music starts while asleep.
        _ = ScreenActivity.shared

        // Round the bottom corners of the screen to match its top ones.
        ScreenCornerMasks.shared.refresh()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenConfigurationDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            forName: Notification.Name.selectedScreenChanged, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                self?.adjustWindowPosition(changeAlpha: true)
            }
        }

        observeSettings()

        // The lock screen, from the system's distributed notifications.
        let lockEvents: [(String, @MainActor @Sendable (AppDelegate, Notification) -> Void)] = [
            ("com.apple.screenIsLocked", { $0.onScreenLocked($1) }),
            ("com.apple.screenIsUnlocked", { $0.onScreenUnlocked($1) }),
        ]
        lockObservers = lockEvents.map { name, handler in
            DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(name), object: nil, queue: .main
            ) { [weak self] notification in
                Task { @MainActor in
                    guard let self else { return }
                    handler(self, notification)
                }
            }
        }

        if !Defaults[.showOnAllDisplays] {
            window = createNotchWindow(for: NSScreen.main ?? NSScreen.screens.first!, with: vm)
        }
        adjustWindowPosition(changeAlpha: true)


        if coordinator.firstLaunch {
            DispatchQueue.main.async {
                self.showOnboardingWindow()
            }
        } else if MusicManager.shared.isNowPlayingDeprecated
            && Defaults[.mediaController] == .nowPlaying
        {
            DispatchQueue.main.async {
                self.showOnboardingWindow(step: .musicPermission)
            }
        }

        previousLayout = .current
    }

    /// Settings that move or rebuild the notch windows, observed here so the Settings
    /// window only has to change the value.
    private func observeSettings() {
        func onChange(_ keys: [Defaults._AnyKey], _ action: @escaping @MainActor (AppDelegate) -> Void) {
            Defaults.publisher(keys: keys, options: [])
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        action(self)
                    }
                }
                .store(in: &settingObservers)
        }

        onChange([.notchHeightMode, .notchHeight, .nonNotchHeightMode, .nonNotchHeight]) {
            $0.adjustWindowPosition()
        }
        onChange([.automaticallySwitchDisplay]) { app in
            app.window?.alphaValue =
                app.coordinator.selectedScreenUUID == app.coordinator.preferredScreenUUID ? 1 : 0
        }
        onChange([.showOnAllDisplays]) { app in
            app.cleanupWindows(shouldInvert: true)
            app.adjustWindowPosition(changeAlpha: true)
        }
    }

    @objc func screenConfigurationDidChange() {
        let layout = ScreenLayout.current
        let screensChanged = layout != previousLayout
        previousLayout = layout

        if screensChanged {
            DispatchQueue.main.async { [weak self] in
                self?.cleanupWindows()
                self?.adjustWindowPosition()
            }
        }
    }

    @objc func adjustWindowPosition(changeAlpha: Bool = false) {
        if Defaults[.showOnAllDisplays] {
            let currentScreenUUIDs = Set(NSScreen.screens.compactMap { $0.displayUUID })

            // Remove windows for screens that no longer exist
            for uuid in windows.keys where !currentScreenUUIDs.contains(uuid) {
                if let window = windows.removeValue(forKey: uuid) {
                    closeNotchWindow(window)
                    viewModels.removeValue(forKey: uuid)
                }
            }

            // Create or update windows for all screens
            for screen in NSScreen.screens {
                guard let uuid = screen.displayUUID else { continue }
                
                if windows[uuid] == nil {
                    let viewModel = NotchViewModel(screenUUID: uuid)
                    let window = createNotchWindow(for: screen, with: viewModel)

                    windows[uuid] = window
                    viewModels[uuid] = viewModel
                }

                if let window = windows[uuid], let viewModel = viewModels[uuid] {
                    positionWindow(window, on: screen, changeAlpha: changeAlpha)
                    viewModel.resizeInPlace()
                }
            }
        } else {
            let selectedScreen: NSScreen

            if let preferredScreen = NSScreen.screen(withUUID: coordinator.preferredScreenUUID ?? "") {
                coordinator.selectedScreenUUID = coordinator.preferredScreenUUID ?? ""
                selectedScreen = preferredScreen
            } else if Defaults[.automaticallySwitchDisplay], let mainScreen = NSScreen.main,
                      let mainUUID = mainScreen.displayUUID {
                coordinator.selectedScreenUUID = mainUUID
                selectedScreen = mainScreen
            } else {
                if let window = window {
                    window.alphaValue = 0
                }
                return
            }

            vm.screenUUID = selectedScreen.displayUUID

            if window == nil {
                window = createNotchWindow(for: selectedScreen, with: vm)
            }

            if let window = window {
                positionWindow(window, on: selectedScreen, changeAlpha: changeAlpha)
                vm.resizeInPlace()
            }
        }
    }

    private func showOnboardingWindow(step: OnboardingStep = .welcome) {
        if onboardingWindowController == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 600),
                styleMask: [.titled, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.center()
            window.title = "Onboarding"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.contentView = NSHostingView(
                rootView: OnboardingView(
                    step: step,
                    onFinish: {
                        window.orderOut(nil)
//                        NSApp.setActivationPolicy(.accessory)
                        window.close()
                        NSApp.deactivate()
                    },
                    onOpenSettings: {
                        window.close()
                        SettingsWindowController.shared.showWindow()
                    }
                ))
            window.isRestorable = false
            window.identifier = NSUserInterfaceItemIdentifier("OnboardingWindow")

            onboardingWindowController = NSWindowController(window: window)
        }

//        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindowController?.window?.makeKeyAndOrderFront(nil)
        onboardingWindowController?.window?.orderFrontRegardless()
    }
}

extension Notification.Name {
    /// The display chosen in Settings changed (it's not a Defaults key, so it's posted).
    static let selectedScreenChanged = Notification.Name("SelectedScreenChanged")
}
