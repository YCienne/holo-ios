import HoloCore
import Testing

@Suite("Room codes")
struct RoomCodeTests {
    @Test("Tidies what people type", arguments: ["AB3XQZ", "ab3xqz", " AB3 XQZ ", "Ab3Xqz\n"])
    func tidies(typed: String) {
        #expect(RoomCode(typed)?.text == "AB3XQZ")
    }

    @Test("Refuses anything that can't be a code", arguments: [
        "", "AB3XQ", "AB3XQZZ", "AB0XQZ", "ABOXQZ", "AB1XQZ", "ABIXQZ", "ABLXQZ", "AB-XQZ", "ÀB3XQZ", "../../",
        "AB3Xß", "AB3Xﬀ",
    ])
    func refuses(typed: String) {
        #expect(RoomCode(typed) == nil)
    }
}
