import AVKit
import SwiftUI

/// The system's AirPlay button: the narration plays on an AirPlay speaker or an Apple TV (or a TV
/// that takes AirPlay) instead of the phone. The list, the devices and the sending are all the
/// system's; the app sends nothing itself. Now Playing and the remote commands follow the audio.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        #if !targetEnvironment(macCatalyst)
        picker.prioritizesVideoDevices = false
        #endif
        picker.tintColor = .label
        picker.activeTintColor = .tintColor
        picker.backgroundColor = .clear
        picker.accessibilityLabel = String(localized: "AirPlay")
        picker.accessibilityHint = String(localized: "Plays the narration on a speaker or a TV.")
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}
