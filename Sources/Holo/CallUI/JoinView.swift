import HoloCore
import SwiftUI

/// The first screen: type a room code and join that room.
struct JoinView: View {
    @State private var session = RoomSession()
    @State private var typedCode = ""
    @State private var codeIsInvalid = false
    @FocusState private var codeIsFocused: Bool

    var body: some View {
        NavigationStack { form }
    }

    private var form: some View {
        VStack(spacing: 24) {
            Text("Holo")
                .font(.largeTitle.bold())

            TextField("Room code", text: $typedCode)
                .font(.title2.monospaced())
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.join)
                .focused($codeIsFocused)
                .disabled(session.state.isActive)
                .onSubmit(join)
                .onChange(of: typedCode) { codeIsInvalid = false }

            if session.state.isActive {
                Button("Leave", role: .cancel) { session.leave() }
                    .buttonStyle(.bordered)
            } else {
                Button("Join", action: join)
                    .buttonStyle(.borderedProminent)
                    .disabled(typedCode.isEmpty)
            }

            HStack(spacing: 8) {
                if isBusy {
                    ProgressView()
                }
                Text(message)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if session.state == .inCall {
                Text("Movement: \(session.movementRate) a second")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .controlSize(.large)
        .padding()
        .toolbar {
            if !session.state.isActive {
                NavigationLink("Figure") { FigurePreview() }
            }
        }
        // A locked phone drops the call, and listening involves no touches.
        .onChange(of: session.state.isActive) { _, isActive in
            UIApplication.shared.isIdleTimerDisabled = isActive
        }
    }

    private func join() {
        guard let room = RoomCode(typedCode) else {
            codeIsInvalid = true
            return
        }
        typedCode = room.text
        codeIsFocused = false
        session.join(room)
    }

    private var isBusy: Bool {
        switch session.state {
        case .connecting, .wakingServer, .peerHere, .interrupted: true
        case .idle, .waitingForPeer, .inCall, .ended, .failed: false
        }
    }

    private var message: String {
        if codeIsInvalid { return "Room codes have 6 letters and numbers, without 0, O, 1, I or L." }
        return switch session.state {
        case .idle: "Type the code from the other person."
        case .connecting: "Connecting…"
        case .wakingServer: "The server is waking up. This can take about a minute."
        case .waitingForPeer: "Waiting for the other person"
        case .peerHere: "The other person is here. Connecting the call…"
        case .inCall: "You're connected. You can hear them, but they can't hear you yet."
        case .interrupted: "The connection dropped. Trying to get it back…"
        case .ended: "The other person hung up."
        case .failed(.roomNotFound): "There's no room with this code. Check it, or ask for a new one."
        case .failed(.roomFull): "This room already has two people in it."
        case .failed(.serverUnreachable): "Can't reach the server. Check your connection and try again."
        case .failed(.connectionLost): "The connection to the server was lost. Try joining again."
        case .failed(.callNotConnected): "The call couldn't connect. Try joining again."
        case .failed(.callLost): "The call was lost. Try joining again."
        case .failed(.rejected): "The server couldn't let you in. Try again."
        }
    }
}
