import HoloCore
import Testing

@Test("Joint names match the ones the web app sends")
func jointNamesMatchTheWebApp() {
    // Written out in full on purpose: renaming a case would silently change
    // the name on the network, and this list would catch it.
    let webAppNames: Set<String> = [
        "nose",
        "leftShoulder", "rightShoulder",
        "leftElbow", "rightElbow",
        "leftWrist", "rightWrist",
        "leftHip", "rightHip",
        "leftKnee", "rightKnee",
        "leftAnkle", "rightAnkle",
    ]

    #expect(Set(JointName.allCases.map(\.rawValue)) == webAppNames)
}
