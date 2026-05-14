import Foundation

/// Decodes a `JSONValue` into the caller's declared `T`.
///
/// Strategy: re-encode the `JSONValue` back to a JSON `Data` blob, then run
/// `JSONDecoder` on that blob. This delegates schema/coercion rules to
/// Foundation rather than re-implementing them.
enum RemoteConfigDecoder {
    static func decode<T: Decodable>(_ type: T.Type, from value: JSONValue) throws -> T {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
