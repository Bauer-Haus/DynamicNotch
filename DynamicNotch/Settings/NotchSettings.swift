//
//  NotchSettings.swift
//  DynamicNotch
//
//  Settings, Notch & Island page: what the notch and island share (opening, gestures,
//  full screen), then the notch (the MacBook display's, and its open width), then external
//  displays (a notch, the Dynamic Island or the capsule).
//

import Defaults
import SwiftUI

struct NotchSettings: View {
    @Default(.openNotchOnHover) var openNotchOnHover
    @Default(.minimumHoverDuration) var minimumHoverDuration
    @Default(.enableHaptics) var enableHaptics
    @Default(.enableGestures) var enableGestures
    @Default(.closeGestureEnabled) var closeGestureEnabled
    @Default(.mediaSwipeGestures) var mediaSwipeGestures
    @Default(.gestureSensitivity) var gestureSensitivity
    @Default(.hideNotchOption) var hideNotchOption
    @Default(.notchHeightMode) var notchHeightMode
    @Default(.notchHeight) var notchHeight
    @Default(.nonNotchHeightMode) var nonNotchHeightMode
    @Default(.nonNotchHeight) var nonNotchHeight
    @Default(.roundBottomScreenCorners) var roundBottomScreenCorners
    @Default(.openNotchWidth) var openNotchWidth
    @Default(.externalDisplayStyle) var externalDisplayStyle
    @Default(.islandHidesWhenIdle) var islandHidesWhenIdle

    var body: some View {
        Form {
            // Opening, gestures and full screen work the same on the notch and the island.
            Section {
                Toggle(isOn: $openNotchOnHover) {
                    SettingsLabel(
                        "Open on hover",
                        subtitle: "Otherwise, click the notch or island to open it.",
                        symbol: "cursorarrow.motionlines", color: .blue)
                }
                .onChange(of: openNotchOnHover) {
                    // Without hover, swiping is the other way to open it.
                    if !openNotchOnHover { enableGestures = true }
                }
                if openNotchOnHover {
                    SettingsSlider(
                        label: SettingsLabel("Hover delay", symbol: "timer", color: .blue),
                        value: $minimumHoverDuration, range: 0...1, step: 0.1
                    ) { String(format: "%.1f s", $0) }
                }
                Toggle(isOn: $enableHaptics) {
                    SettingsLabel(
                        "Haptic feedback",
                        subtitle: "A tap on the trackpad as it opens.",
                        symbol: "hand.tap.fill", color: .blue)
                }
            } header: {
                SettingsSectionHeader("Opening", scope: "Notch and island")
            }

            Section {
                Toggle(isOn: $enableGestures) {
                    SettingsLabel(
                        "Two-finger swipes",
                        subtitle: "Swipe down on the notch or island to open it.",
                        symbol: "hand.draw.fill", color: .purple)
                }
                .disabled(!openNotchOnHover)
                if enableGestures {
                    Toggle(isOn: $closeGestureEnabled) {
                        SettingsLabel("Swipe up to close", symbol: "arrow.up", color: .purple)
                    }
                    Toggle(isOn: $mediaSwipeGestures) {
                        SettingsLabel(
                            "Swipe sideways to change track",
                            symbol: "arrow.left.and.right", color: .purple)
                    }
                    Picker(selection: $gestureSensitivity) {
                        Text("Low").tag(CGFloat(300))
                        Text("Medium").tag(CGFloat(200))
                        Text("High").tag(CGFloat(100))
                    } label: {
                        SettingsLabel("Sensitivity", symbol: "dial.medium.fill", color: .purple)
                    }
                    .pickerStyle(.segmented)
                }
            } header: {
                SettingsSectionHeader("Gestures", scope: "Notch and island")
            }

            Section {
                Picker(selection: $hideNotchOption) {
                    Text("Always").tag(HideNotchOption.always)
                    Text("When the music app is full screen").tag(HideNotchOption.nowPlayingOnly)
                    Text("Never").tag(HideNotchOption.never)
                } label: {
                    SettingsLabel(
                        "Hide in full screen",
                        subtitle: "Move the notch or island out of the way of a full-screen app.",
                        symbol: "arrow.up.left.and.arrow.down.right", color: .orange)
                }
            } header: {
                SettingsSectionHeader("Full screen", scope: "Notch and island")
            }

            // Screens with a camera notch always show the notch.
            Section {
                heightPicker(
                    "Closed height", symbol: "arrow.up.and.down", mode: $notchHeightMode,
                    options: [(.matchRealNotchSize, "Notch"), (.matchMenuBar, "Menu bar"), (.custom, "Custom")])
                if notchHeightMode == .custom {
                    SettingsSlider(
                        label: SettingsLabel("Height", symbol: "arrow.up.and.down", color: .teal),
                        value: $notchHeight, range: 15...45, step: 1
                    ) { "\(Int($0)) pt" }
                }
                Toggle(isOn: $roundBottomScreenCorners) {
                    SettingsLabel(
                        "Round bottom screen corners",
                        subtitle: "Black corners at the bottom of the screen to match the top.",
                        symbol: "rectangle.roundedbottom", color: .teal)
                }
            } header: {
                SettingsSectionHeader("MacBook display", symbol: "macbook", scope: "Notch")
            } footer: {
                SettingsFooter("A display with a camera notch always shows the notch.")
            }

            // The island and capsule always open to Apple's size, so this is the notch's alone.
            Section {
                Picker(selection: $openNotchWidth) {
                    Text("Apple").tag(OpenNotchWidth.apple)
                    Text("Match notch").tag(OpenNotchWidth.matchNotch)
                } label: {
                    SettingsLabel(
                        "Open width",
                        subtitle: "Apple's island size, or a wider one to suit the notch.",
                        symbol: "arrow.left.and.right", color: .teal)
                }
                .pickerStyle(.segmented)
            } header: {
                SettingsSectionHeader("Open notch", scope: "Notch")
            } footer: {
                SettingsFooter(externalDisplayStyle == .notch
                    ? "The notch on the MacBook display and on external displays."
                    : "The notch on the MacBook display. The \(externalStyleName) on external displays always opens to Apple's size.")
            }

            // Displays without a notch: a notch hanging from the top edge, or a floating island
            // (Apple's Dynamic Island, or the capsule: the same island, narrower while playing).
            Section {
                Picker(selection: $externalDisplayStyle) {
                    Text("Notch").tag(ExternalDisplayStyle.notch)
                    Text("Dynamic Island").tag(ExternalDisplayStyle.island)
                    Text("Capsule").tag(ExternalDisplayStyle.capsule)
                } label: {
                    SettingsLabel(
                        "Show as",
                        subtitle: "A notch from the top edge, or a floating island.",
                        symbol: "capsule.fill", color: .indigo)
                }
                .pickerStyle(.segmented)
                if externalDisplayStyle == .notch {
                    heightPicker(
                        "Closed height", symbol: "arrow.up.and.down", mode: $nonNotchHeightMode,
                        options: [(.matchMenuBar, "Menu bar"), (.matchRealNotchSize, "Notch"), (.custom, "Custom")],
                        color: .indigo)
                    if nonNotchHeightMode == .custom {
                        SettingsSlider(
                            label: SettingsLabel("Height", symbol: "arrow.up.and.down", color: .indigo),
                            value: $nonNotchHeight, range: 0...40, step: 1
                        ) { "\(Int($0)) pt" }
                    }
                } else {
                    Toggle(isOn: $islandHidesWhenIdle) {
                        SettingsLabel(
                            "Hide the \(externalStyleName) when nothing is playing",
                            symbol: "eye.slash", color: .indigo)
                    }
                }
            } header: {
                SettingsSectionHeader(
                    "External displays", symbol: "display", scope: externalStyleTag)
            } footer: {
                switch externalDisplayStyle {
                case .notch:
                    SettingsFooter("The notch hangs from the top edge, like the MacBook display's.")
                case .island:
                    SettingsFooter("Apple's Dynamic Island, closed and open. While music plays, the cover and waveform sit at either end.")
                case .capsule:
                    SettingsFooter("The Dynamic Island, narrower while music plays so the cover sits beside the waveform. It opens to the same size.")
                }
            }
        }
    }

    /// The external displays' style as a sentence names it.
    private var externalStyleName: String {
        switch externalDisplayStyle {
        case .notch: "notch"
        case .island: "Dynamic Island"
        case .capsule: "capsule"
        }
    }

    /// The external displays' style as the section's tag names it.
    private var externalStyleTag: LocalizedStringKey {
        switch externalDisplayStyle {
        case .notch: "Notch"
        case .island: "Dynamic Island"
        case .capsule: "Capsule"
        }
    }

    private func heightPicker(
        _ title: LocalizedStringKey, symbol: String, mode: Binding<WindowHeightMode>,
        options: [(WindowHeightMode, LocalizedStringKey)], color: Color = .teal
    ) -> some View {
        Picker(selection: mode) {
            ForEach(options, id: \.0) { option in
                Text(option.1).tag(option.0)
            }
        } label: {
            SettingsLabel(title, symbol: symbol, color: color)
        }
    }
}
