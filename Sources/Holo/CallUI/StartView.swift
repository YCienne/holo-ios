import HoloCore
import SwiftUI

/// The first screen. It only shows that the app runs and can use `HoloCore`,
/// until joining a call replaces it.
struct StartView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("Holo")
                .font(.largeTitle.bold())
            Text("Ready to follow \(JointName.allCases.count) joints")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
    }
}
