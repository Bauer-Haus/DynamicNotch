//
//  MusicSettings.swift
//  DynamicNotch
//
//  Settings, Music page: the music source, the collapsed player and the open player. (Hiding
//  in full screen is on the Notch & Island page, with the other settings for where it shows.)
//

import Defaults
import SwiftUI

struct MusicSettings: View {
    @ObservedObject var coordinator = NotchCoordinator.shared
    @Default(.mediaController) var mediaController
    @Default(.closedWaveformStillUntilHovered) var closedWaveformStillUntilHovered
    @Default(.waitInterval) var waitInterval
    @Default(.enableLyrics) var enableLyrics

    var body: some View {
        Form {
            Section {
                Picker(selection: $mediaController) {
                    ForEach(MediaControllerType.available) { controller in
                        Text(controller.rawValue).tag(controller)
                    }
                } label: {
                    SettingsLabel("Music source", symbol: "music.note", color: .pink)
                }
            } footer: {
                if !MusicManager.shared.isNowPlayingDeprecated {
                    SettingsFooter("Now Playing works with every music and video app.")
                }
            }

            Section {
                Toggle(isOn: $coordinator.musicLiveActivityEnabled.animation()) {
                    SettingsLabel(
                        "Show what's playing",
                        subtitle: "The album cover and waveform either side of the notch, or inside the island or capsule.",
                        symbol: "waveform", color: .pink)
                }
                if coordinator.musicLiveActivityEnabled {
                    Picker(selection: $closedWaveformStillUntilHovered) {
                        Text("Always moving").tag(false)
                        Text("Still until hovered").tag(true)
                    } label: {
                        SettingsLabel(
                            "Collapsed waveform",
                            subtitle: "Still until hovered is like Apple's MacBook island.",
                            symbol: "waveform.path", color: .pink)
                    }
                    Stepper(value: $waitInterval, in: 0...10, step: 1) {
                        HStack {
                            SettingsLabel(
                                "Keep showing after pausing",
                                symbol: "pause.fill", color: .pink)
                            Spacer()
                            Text("\(Int(waitInterval)) s")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader("Collapsed player", scope: "Notch and island")
            }

            Section {
                ControlRowEditor()
                Toggle(isOn: $enableLyrics) {
                    SettingsLabel(
                        "Lyrics",
                        subtitle: "The current line under the artist's name.",
                        symbol: "quote.bubble.fill", color: .pink)
                }
            } header: {
                SettingsSectionHeader("Open player", scope: "Notch and island")
            }
        }
    }
}
