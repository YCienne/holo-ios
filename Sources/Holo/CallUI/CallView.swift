import ARKit
import HoloCore
import RealityKit
import SwiftUI

/// The call: the other person in my room, with the controls on top.
struct CallView: View {
    let session: RoomSession
    @State private var room = RoomScene()
    @State private var tracker = BodyTracker()
    @State private var meter = CallMeter()
    @State private var wantsHologram = true
    @Environment(\.scenePhase) private var phase

    var body: some View {
        figure
            .ignoresSafeArea()
            .overlay(alignment: .top) { labels }
            .overlay(alignment: .bottom) { controls }
            .onAppear {
                room.start(showing: session.movement(at:))
                updateTracking()
            }
            // No camera means no movement to send, so tell them.
            .onChange(of: canSendHologram) { updateTracking() }
            // iOS stops the cameras when the screen locks or another app comes
            // in front, so say that the hologram is off. The voices carry on.
            .onChange(of: phase == .background) { updateTracking() }
            .onDisappear {
                meter.stop()
                tracker.stop()
                room.stop()
            }
    }

    @ViewBuilder
    private var figure: some View {
        if room.isOnStage {
            SceneView(view: room.stageView)
        } else {
            SceneView(view: room.view)
                .onTapGesture { room.place(at: $0) }
        }
    }

    private var labels: some View {
        VStack(spacing: 8) {
            if let notice = session.peer.notice(in: session.state, isIdle: room.isIdle) {
                label(text(for: notice))
            }
            if session.state == .inCall, session.quality == .frozen {
                label("Your connection is weak. They can hear you, but don't see you move.")
            }
            if session.microphone == .refused {
                label("They can't hear you. Tap the microphone button to allow it in Settings.")
            }
            if room.isOnStage {
                if wantsHologram, !tracker.seesBody {
                    label("Stand your iPhone upright, and step back until it sees you")
                }
            } else if let hint = room.hint {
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
                moreButton
                if canSendHologram, BodyTracker.isSupported {
                    roundButton(
                        room.isOnStage ? "Show them in my room" : "Send my whole body",
                        room.isOnStage ? "house.fill" : "figure.stand"
                    ) { switchStage() }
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
            wantsHologram = !isOn
            updateTracking()
        }
        .tint(isOn ? nil : .red)
        .disabled(!canSendHologram)
    }

    /// Follows our face from the room, or our whole body from the stage, or
    /// nothing at all. Turning it off stops the front camera first, then the
    /// sending, and only then tells the other person.
    private func updateTracking() {
        guard wantsHologram, canSendHologram, phase != .background else {
            room.stopTrackingFace()
            tracker.stop()
            session.setHologram(.off)
            return
        }
        session.setHologram(.on)
        if room.isOnStage {
            tracker.start(loudness: session.voiceLoudness) { time, joints, readFace in
                session.sendMovement(at: time, joints: joints, reading: readFace)
            }
        } else {
            tracker.stop()
            room.trackFace { time, readFace in session.sendMovement(at: time, reading: readFace) }
        }
    }

    /// The front camera can only follow a body while the back camera is off.
    private func switchStage() {
        if room.isOnStage {
            tracker.stop() // Before the room takes the camera back.
            room.leaveStage()
        } else {
            room.enterStage()
        }
        updateTracking()
    }

    /// What's needed now and then, so that the other buttons fit beside it.
    private var moreButton: some View {
        Menu("More", systemImage: "ellipsis") {
            if room.hasCharacter {
                Button(
                    room.showsCharacter ? "Show the points figure" : "Show the realistic character",
                    systemImage: room.showsCharacter ? "circle.dotted" : "person.crop.circle"
                ) { room.switchFigure() }
            }
            Button(meter.isRunning ? "Stop measuring" : "Measure", systemImage: "gauge") {
                if meter.isRunning { meter.stop() } else { meter.start(session, room, tracker) }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .background(.regularMaterial, in: .capsule)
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

private struct SceneView: UIViewRepresentable {
    let view: ARView

    func makeUIView(context: Context) -> ARView { view }
    func updateUIView(_ view: ARView, context: Context) {}
}
