import Foundation
import HoloCore
import Testing

@Suite("ICE settings")
struct IceServerTests {
    private func list(_ json: String) throws -> [IceServer] {
        try IceServer.list(from: Data(json.utf8))
    }

    // MARK: Carried over from the web app's fetchIceConfig.test.ts

    @Test("Accepts a list of addresses, or just one", arguments: [
        #"{"iceServers":[{"urls":["stun:a.example.com"]}]}"#,
        #"{"iceServers":[{"urls":"stun:a.example.com"}]}"#,
    ])
    func acceptsAddresses(json: String) throws {
        #expect(try list(json) == [IceServer(urls: ["stun:a.example.com"])])
    }

    @Test("Keeps a relay's login")
    func keepsLogin() throws {
        let json = #"{"iceServers":[{"urls":["stun:a.example.com"]},{"urls":["turn:b.example.com"],"username":"test-user","credential":"test-credential"}]}"#
        #expect(try list(json) == [
            IceServer(urls: ["stun:a.example.com"]),
            IceServer(urls: ["turn:b.example.com"], username: "test-user", credential: "test-credential"),
        ])
    }

    @Test("Refuses an unexpected shape", arguments: [#"{"foo":"bar"}"#, #"{"iceServers":[{"urls":[42]}]}"#])
    func refusesWrongShape(json: String) {
        #expect(throws: DecodingError.self) { try list(json) }
    }

    @Test("Refuses a relay without a complete login", arguments: ["turn:b.example.com", "turns:b.example.com", "TURN:b.example.com"])
    func refusesRelayWithoutLogin(url: String) {
        for login in ["", #","username":"test-user""#, #","username":"","credential":"""#] {
            #expect(throws: DecodingError.self) { try list(#"{"iceServers":[{"urls":["\#(url)"]\#(login)}]}"#) }
        }
    }

    // MARK: Added here

    @Test("Refuses a list with no usable server", arguments: [#"{"iceServers":[]}"#, #"{"iceServers":[{"urls":[]}]}"#])
    func refusesEmptyList(json: String) {
        #expect(throws: (any Error).self) { try list(json) }
    }

    @Test("Keeps a relay listed next to a server without addresses")
    func skipsServerWithoutAddresses() throws {
        let json = #"{"iceServers":[{"urls":[]},{"urls":["turn:b.example.com"],"username":"u","credential":"c"}]}"#
        #expect(try list(json) == [IceServer(urls: ["turn:b.example.com"], username: "u", credential: "c")])
    }
}
