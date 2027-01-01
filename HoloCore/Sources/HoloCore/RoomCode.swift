/// A room code that has the right form. The room itself may not exist.
public struct RoomCode: Equatable, Sendable {
    public static let length = 6
    /// The server's alphabet: no 0, O, 1, I or L, which are easy to mix up.
    private static let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    public let text: String

    /// Accepts what people type: small letters and stray spaces are fine. The
    /// server only knows the capitals.
    public init?(_ typed: String) {
        let text = typed.filter { !$0.isWhitespace }.uppercased()
        guard text.count == Self.length, text.allSatisfy(Self.alphabet.contains) else { return nil }
        self.text = text
    }
}
