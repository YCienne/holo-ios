import Foundation

/// A message from the network whose `type` is known but whose other fields
/// haven't been checked yet.
struct IncomingMessage {
    let type: String
    private let data: Data

    private struct TypeField: Decodable {
        let type: String
    }

    init(_ text: String) throws(MessageError) {
        data = Data(text.utf8)
        do {
            type = try JSONDecoder().decode(TypeField.self, from: data).type
        } catch DecodingError.dataCorrupted {
            throw .notJSON
        } catch {
            // Valid JSON, but not an object with a text `type`.
            throw .missingType
        }
    }

    /// Reads the fields this type needs. Extra fields are ignored, so the
    /// protocol can gain some without breaking this app.
    func fields<Fields: Decodable>(_: Fields.Type) throws(MessageError) -> Fields {
        do {
            return try JSONDecoder().decode(Fields.self, from: data)
        } catch {
            throw .malformed(type: type)
        }
    }
}

extension Encodable {
    /// The message as one line of JSON, with its keys in a fixed order.
    func messageText() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
}
