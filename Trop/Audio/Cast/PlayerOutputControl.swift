//
//  PlayerOutputControl.swift
//  Trop
//

import SwiftUI
import AVKit
import Combine

/// Output button: a menu to play through AirPlay or on a Google Cast device.
struct PlayerAirPlayControl: View {
    @State private var output = Self.currentOutput
    @State private var routePicker = AirPlayRoutePicker()
    private var cast: CastController { .shared }

    private static var currentOutput: String? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first?.uid
    }

    var body: some View {
        Menu {
            Button {
                routePicker.present()
            } label: {
                Label("AirPlay", systemImage: "airplayaudio")
            }
            Button {
                cast.presentPicker()
            } label: {
                // The Cast icon shipped with the Cast SDK.
                Label {
                    Text(cast.deviceName ?? "Google Cast")
                } icon: {
                    Image(cast.isCasting ? "GoogleCastConnected" : "GoogleCast")
                }
            }
        } label: {
            Group {
                if cast.isCasting {
                    Image("GoogleCastConnected")
                } else {
                    Image(systemName: "airplayaudio")
                        .font(.title3)
                }
            }
            // Moves when the output changes: another AirPlay route or a Cast device.
            .glyphMotion(.routeShift, trigger: cast.isCasting ? cast.deviceName : output)
            .foregroundStyle(cast.isCasting ? .white : .white.opacity(0.7))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        // The system picker needs a view on screen to present from.
        .background(AirPlayButton(picker: routePicker.view).allowsHitTesting(false))
        .accessibilityLabel(cast.isCasting ? "Google Cast" : "AirPlay")
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
            output = Self.currentOutput
        }
    }
}

/// Holds an AVRoutePickerView so a menu item can open the AirPlay picker.
@MainActor
final class AirPlayRoutePicker {
    let view: AVRoutePickerView = {
        let picker = AVRoutePickerView()
        picker.tintColor = .clear
        picker.activeTintColor = .clear
        picker.prioritizesVideoDevices = false
        return picker
    }()

    /// Taps the picker's own button, as AVRoutePickerView has no call to open it; waits for the menu to close first.
    func present() {
        Task { @MainActor [view] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let control = Self.firstControl(in: view) else {
                Log.player.error("AirPlay picker has no button to tap")
                return
            }
            // iOS 26 wires the picker to the primary action; older systems to touch up.
            let event: UIControl.Event = control.allControlEvents.contains(.primaryActionTriggered) ? .primaryActionTriggered : .touchUpInside
            control.sendActions(for: event)
        }
    }

    private static func firstControl(in view: UIView) -> UIControl? {
        for subview in view.subviews {
            if let control = subview as? UIControl { return control }
            if let control = firstControl(in: subview) { return control }
        }
        return nil
    }
}

// MARK: - AirPlayButton
struct AirPlayButton: UIViewRepresentable {
    let picker: AVRoutePickerView

    func makeUIView(context: UIViewRepresentableContext<Self>) -> AVRoutePickerView {
        picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: UIViewRepresentableContext<Self>) {}
}
