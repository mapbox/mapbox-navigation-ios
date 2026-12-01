#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case guidemap
}

extension RestStop {
    init(nro restStop: NRORestStop, context: NROBuildContext) throws {
        let bytes = restStop.unrecognizedProperties
        guard let nroType = restStop.type,
              let type = NROEnums.restStopType(
                  nroType,
                  raw: { FlexBuffers.string(forKey: CodingKeys.type.stringValue, in: bytes) }
              )
        else { throw NROBuildError.missingField(CodingKeys.type) }
        self.type = type
        self.name = restStop.name
        self.amenities = try restStop.hasAmenities
            ? context.array(count: restStop.amenitiesCount) { index in
                try restStop.amenities(at: index).map { try Amenity(nro: $0) }
            }
            : nil
        self.foreignMembers = context.foreignMembers(
            bytes,
            excluding: CodingKeys.self,
            adding: Self.unmodeledMembers(of: restStop)
        )
    }
}

extension RestStop {
    private static func unmodeledMembers(of restStop: NRORestStop) -> JSONObject {
        var members = JSONObject()
        if let guidemap = restStop.guidemap {
            members[NROKey.guidemap.stringValue] = JSONValue.string(guidemap)
        }
        return members
    }
}

extension NROEnums {
    static func restStopType(_ value: NRORestStopType, raw: () -> String?) -> RestStop.StopType? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .restarea: return .restArea
            case .servicearea: return .serviceArea
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { RestStop.StopType(rawValue: $0) }
        }
    }
}
#endif
