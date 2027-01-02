import Foundation

/// A room code that has the right form. The room itself may not exist.
public struct RoomCode: Equatable, Sendable {
    public static let length = 6
    /// The server's alphabet: no 0, O, 1, I or L, which are easy to mix up.
    private static let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    public let text: String

    /// Accepts what people type, or the whole link they were sent. Small letters
    /// and stray spaces are fine: the server only knows the capitals.
    public init?(_ typed: String) {
        var typed = typed.filter { !$0.isWhitespace }
        if typed.contains("://") {
            let items = URLComponents(string: typed)?.queryItems
            typed = items?.first { $0.name == "room" }?.value ?? ""
        }
        // Some letters become two capitals, such as ß to SS, which could turn
        // a mistyped code into someone else's.
        guard typed.allSatisfy(\.isASCII) else { return nil }
        let text = typed.uppercased()
        guard text.count == Self.length, text.allSatisfy(Self.alphabet.contains) else { return nil }
        self.text = text
    }

    /// The web app's page for this room, to send to the other person.
    public var inviteLink: URL? {
        URL(string: "https://holo-call.onrender.com/?room=\(text)")
    }
}
