import ARKit
import HoloCore
import RealityKit
import SwiftUI

/// The call: the other person in my room, with the controls on top.
struct CallView: View {
    let session: RoomSession
    @State private var room = RoomScene()
    @State private var meter = CallMeter()

    var body: some View {
        RoomView(room: room)
            .onTapGesture { room.place(at: $0) }
            .ignoresSafeArea()
            .overlay(alignment: .top) { labels }
            .overlay(alignment: .bottom) { controls }
            .onAppear {
                room.start(showing: session.movement(at:))
                if session.hologram == .on { setHologram(.on) }
            }
            .onChange(of: room.hint) { _, hint in
                // No camera means no movement to send, so tell them.
                if hint == .cameraDenied || hint == .unavailable { setHologram(.off) }
            }
            .onDisappear {
                meter.stop()
                room.stop()
            }
    }

    private var labels: some View {
        VStack(spacing: 8) {
            if let notice = session.peer.notice(in: session.state, isIdle: room.isIdle) {
                label(text(for: notice))
            }
            if session.microphone == .refused {
                label("They can't hear you. Tap the microphone button to allow it in Settings.")
            }
            if let hint = room.hint {
                label(text(for: hint))
            }
        }
        .padding()
        .allowsHitTesting(false)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            CallMeterView(meter: meter)
            HStack(spacing: 12) {
                roundButton(meter.isRunning ? "Stop measuring" : "Measure", "gauge") {
                    if meter.isRunning { meter.stop() } else { meter.start(session, room) }
                }
                .tint(meter.isRunning ? .red : nil)

                if room.hasCharacter {
                    roundButton(
                        room.showsCharacter ? "Show the points figure" : "Show the realistic character",
                        room.showsCharacter ? "circle.dotted" : "person.fill"
                    ) { room.switchFigure() }
                }
                microphoneButton
                hologramButton

                Button("Leave", role: .destructive) { session.leave() }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding()
    }

    private var canSendHologram: Bool {
        RoomScene.canTrackFace && room.hint != .cameraDenied && room.hint != .unavailable
    }

    private var hologramButton: some View {
        let isOn = session.hologram == .on
        return roundButton(isOn ? "Turn my hologram off" : "Turn my hologram on", isOn ? "person.fill" : "person.slash.fill") {
            setHologram(isOn ? .off : .on)
        }
        .tint(isOn ? nil : .red)
        .disabled(!canSendHologram)
    }

    /// Turning it off stops the front camera first, then the sending, and only
    /// then tells the other person.
    private func setHologram(_ state: HologramState) {
        if state == .on, canSendHologram {
            session.setHologram(.on)
            room.trackFace(session.sendMovement)
        } else {
            room.stopTrackingFace()
            session.setHologram(.off)
        }
    }

    @ViewBuilder
    private var microphoneButton: some View {
        switch session.microphone {
        case .on:
            roundButton("Mute", "mic.fill") { session.setMuted(true) }
        case .muted:
            roundButton("Unmute", "mic.slash.fill") { session.setMuted(false) }
                .tint(.red)
        case .refused:
            roundButton("Open Settings", "mic.slash.fill") { openSettings() }
        }
    }

    private func roundButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .background(.regularMaterial, in: .capsule)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: .capsule)
    }

    private func text(for notice: PeerStatus.Notice) -> String {
        switch notice {
        case .reconnecting: "Reconnecting…"
        case .hologramPaused: "Hologram paused"
        case .weakConnection: "Weak connection"
        case .noMovement: "Waiting for their movement"
        }
    }

    private func text(for hint: RoomScene.Hint) -> String {
        switch hint {
        case .cameraDenied: "Holo needs the camera to show them in your room. Allow it in Settings. You can still talk."
        case .unavailable: "Your room can't be shown right now. You can still talk."
        case .lookForFloor: "Point at the floor and move your iPhone slowly"
        case .tapFloor: "Tap the floor where they should stand"
        case .thatIsNotTheFloor: "That isn't the floor. Tap the floor instead."
        }
    }
}

private struct RoomView: UIViewRepresentable {
    let room: RoomScene

    func makeUIView(context: Context) -> ARView { room.view }
    func updateUIView(_ view: ARView, context: Context) {}
}
