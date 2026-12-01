#if canImport(MapboxNavigationNative)
import Foundation
import MapboxNavigationNative
import Turf

/// A schema enum value, or the raw string of a value that this schema does not know.
public enum NROEnumValue<Value: Equatable>: Equatable {
    case known(Value)
    case unknown(raw: String?)
}

public enum NROReading {
    /// Generated enums read as `unknown` both for an absent field and for an unrecognized value, so the raw string
    /// is looked up only in that case: in `unrecognizedValue` for enum wrapper tables, or under the field key in
    /// `unrecognized_properties` for plain enum fields (`FlexBuffers.string(forKey:in:)`).
    public static func enumValue<Value: Equatable>(
        _ value: Value,
        unknownCase: Value,
        raw: @autoclosure () -> String?
    ) -> NROEnumValue<Value> {
        value == unknownCase ? .unknown(raw: raw()) : .known(value)
    }

    public static func coordinates(count: Int32, at index: (Int32) -> NROCoordinate?) -> [LocationCoordinate2D] {
        guard count > 0 else { return [] }
        var result: [LocationCoordinate2D] = []
        result.reserveCapacity(Int(count))
        for i in 0..<count {
            guard let coordinate = index(i) else { break }
            result.append(LocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }
        return result
    }
}
#endif
