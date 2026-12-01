#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

enum NROBuildError: Error, CustomStringConvertible {
    case noRoute
    case missingField(any CodingKey)
    case invalidValue(field: any CodingKey, value: String?)

    var description: String {
        switch self {
        case .noRoute:
            return "The native route object contains no route."
        case .missingField(let field):
            return "The native route object lacks the required field `\(field.stringValue)`."
        case .invalidValue(let field, let value):
            return "The native route object has an invalid value for `\(field.stringValue)`: \(value ?? "nil")."
        }
    }
}

/// What the JSON path reads from `Decoder.userInfo`, plus per-conversion state.
struct NROBuildContext {
    let options: DirectionsOptions

    /// Mirrors `CodingUserInfoKey.includesForeignMembers`: without it the JSON path leaves every
    /// `foreignMembers` empty, so the native path must not spend time building them either.
    let includesForeignMembers: Bool

    /// One formatter per conversion, as `ISO8601DateFormatter` is expensive to create.
    let iso8601Formatter = ISO8601DateFormatter()

    init(options: DirectionsOptions, includesForeignMembers: Bool) {
        self.options = options
        self.includesForeignMembers = includesForeignMembers
    }

    func require<T>(_ value: T?, _ field: some CodingKey) throws -> T {
        guard let value else { throw NROBuildError.missingField(field) }
        return value
    }

    /// Elements of a generated table vector; `nil` elements (absent field) are skipped.
    func array<T>(count: Int32, _ element: (Int32) throws -> T?) rethrows -> [T] {
        guard count > 0 else { return [] }
        var result: [T] = []
        result.reserveCapacity(Int(count))
        for index in 0..<count {
            if let value = try element(index) {
                result.append(value)
            }
        }
        return result
    }

    /// The keys of `keyTypes` are dropped, as they never reach the JSON path's foreign members; pass the same
    /// `CodingKeys` types that the type's `init(from:)` passes to `decodeForeignMembers(notKeyedBy:with:)`.
    /// `extra` carries schema fields that Swift does not model and therefore keeps only as foreign members.
    func foreignMembers(
        _ bytes: @autoclosure () -> [UInt8],
        excluding keyTypes: any (CodingKey & CaseIterable).Type...,
        adding extra: @autoclosure () -> JSONObject = [:]
    ) -> JSONObject {
        guard includesForeignMembers else { return [:] }
        var keys = Set<String>()
        for keyType in keyTypes {
            keys.formUnion(Self.stringValues(of: keyType))
        }
        return FlexBuffers.jsonObject(bytes(), excluding: keys, adding: extra()) ?? extra()
    }

    private static func stringValues<Key: CodingKey & CaseIterable>(of _: Key.Type) -> [String] {
        Key.allCases.map(\.stringValue)
    }

    /// Re-decodes a foreign-member sized JSON fragment through the type's own `Decodable`.
    func decode<T: Decodable>(_ type: T.Type, from value: JSONValue) -> T? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Route and step geometry is already decoded in the buffer (`geometry_numeric`).
    func lineString(
        count: Int32,
        stringIsPresent: @autoclosure () -> Bool,
        at index: (Int32) -> NROCoordinate?
    ) -> LineString? {
        var coordinates = NROReading.coordinates(count: count, at: index)
        if coordinates.isEmpty {
            // An empty `geometry_numeric` is indistinguishable from an absent one, unless the string is there.
            return stringIsPresent() ? LineString([]) : nil
        }
        // Same repair as `LineString(encodedPolyline:precision:)`; only polylines need it.
        if coordinates.count == 1, options.shapeFormat != .geoJSON {
            coordinates.append(coordinates[0])
        }
        return LineString(coordinates)
    }
}

extension JSONValue {
    static func numbers<S: Sequence>(_ values: S) -> JSONValue where S.Element: BinaryInteger {
        .array(values.map { (value: S.Element) -> JSONValue? in .number(Double(value)) })
    }

    static func numbers(_ values: [Double]) -> JSONValue {
        .array(values.map { (value: Double) -> JSONValue? in .number(value) })
    }
}

/// Schema enum to Swift model value, following each Swift enum's `Decodable`. The mappings live next to the
/// builders that use them.
///
/// A schema `unknown` means either "absent" or "string the schema lacks"; `raw` yields the original string in the
/// second case, and Swift's own `init(rawValue:)` gets the final say. `nil` means the value is not mappable, and
/// each caller applies the fallback or error of the matching `Decodable`.
enum NROEnums {}
#endif
