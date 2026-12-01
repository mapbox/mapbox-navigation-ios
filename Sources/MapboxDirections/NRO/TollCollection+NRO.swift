#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension TollCollection {
    init(nro collection: NROTollCollection, context: NROBuildContext) throws {
        let bytes = collection.unrecognizedProperties
        guard let nroType = collection.type,
              let type = NROEnums.tollCollectionType(
                  nroType,
                  raw: { FlexBuffers.string(forKey: CodingKeys.type.stringValue, in: bytes) }
              )
        else { throw NROBuildError.missingField(CodingKeys.type) }
        self.type = type
        self.name = collection.name
        self.foreignMembers = context.foreignMembers(bytes, excluding: CodingKeys.self)
    }
}

extension NROEnums {
    static func tollCollectionType(
        _ value: NROTollCollectionType,
        raw: () -> String?
    ) -> TollCollection.CollectionType? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .tollbooth: return .booth
            case .tollgantry: return .gantry
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { TollCollection.CollectionType(rawValue: $0) }
        }
    }
}
#endif
