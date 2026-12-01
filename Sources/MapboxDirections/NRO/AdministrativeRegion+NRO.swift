#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension AdministrativeRegion {
    init(nro admin: NROAdmin, context: NROBuildContext) throws {
        self.countryCode = try context.require(admin.countryCode, CodingKeys.countryCode)
        self.countryCodeAlpha3 = admin.countryCodeAlpha3
        self.foreignMembers = context.foreignMembers(
            admin.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }
}
#endif
