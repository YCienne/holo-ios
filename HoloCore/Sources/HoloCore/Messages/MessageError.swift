/// Why a message from the network was dropped.
///
/// Safe to log: session descriptions and candidates contain IP addresses, so
/// this never carries a message's fields.
public enum MessageError: Error, Equatable, Sendable {
    case tooLarge
    case notJSON
    case missingType
    case unknownType(String)
    case malformed(type: String)
}

extension MessageError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .tooLarge: "too large"
        case .notJSON: "not valid JSON"
        case .missingType: "no type field"
        // The other side chose this text, so don't let it flood the log.
        case .unknownType(let type): "unknown type \"\(type.prefix(40))\""
        case .malformed(let type): "malformed \(type) message"
        }
    }
}
