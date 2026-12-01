#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension Amenity {
    init(nro amenity: NROAmenity) throws {
        let bytes = amenity.unrecognizedProperties
        guard let type = NROEnums.amenityType(
            amenity.type,
            raw: { FlexBuffers.string(forKey: CodingKeys.type.stringValue, in: bytes) }
        )
        else { throw NROBuildError.invalidValue(field: CodingKeys.type, value: nil) }
        self.type = type
        self.name = amenity.name
        self.brand = amenity.brand
    }
}

extension NROEnums {
    /// `AmenityType` has no `fax` JSON value that matches NavNative's `FAX`, so the JSON path rejects it.
    static func amenityType(_ value: NROAmenityType, raw: () -> String?) -> AmenityType? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .gasstation: return .gasStation
            case .electricchargingstation: return .electricChargingStation
            case .toilet: return .toilet
            case .coffee: return .coffee
            case .restaurant: return .restaurant
            case .snack: return .snack
            case .atm: return .ATM
            case .info: return .info
            case .babycare: return .babyCare
            case .facilitiesfordisabled: return .facilitiesForDisabled
            case .shop: return .shop
            case .telephone: return .telephone
            case .hotel: return .hotel
            case .hotspring: return .hotSpring
            case .shower: return .shower
            case .picnicshelter: return .picnicShelter
            case .post: return .post
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { AmenityType(rawValue: $0) }
        }
    }
}
#endif
