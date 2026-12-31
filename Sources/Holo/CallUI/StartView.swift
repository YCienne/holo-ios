import SwiftUI

/// The first screen. It only shows whether WebRTC works on this phone, until
/// joining a call replaces it.
struct StartView: View {
    private enum Check {
        case running
        case passed
        case failed(String)
    }

    @State private var check = Check.running

    var body: some View {
        VStack(spacing: 8) {
            Text("Holo")
                .font(.largeTitle.bold())
            result
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
        .task {
            do {
                try await PeerConnection.check()
                check = .passed
            } catch {
                check = .failed(error.localizedDescription)
            }
        }
    }

    private var result: Text {
        switch check {
        case .running: Text("Starting WebRTC…")
        case .passed: Text("WebRTC works")
        case .failed(let reason): Text("WebRTC failed: \(reason)")
        }
    }
}
