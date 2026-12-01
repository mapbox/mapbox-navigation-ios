#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension SilentWaypoint {
    init(nro waypoint: NROSilentWaypoint, context: NROBuildContext) {
        self.waypointIndex = Int(waypoint.waypointIndex)
        self.distanceFromStart = waypoint.distanceFromStart
        self.shapeCoordinateIndex = Int(waypoint.geometryIndex)
        self.foreignMembers = context.foreignMembers(
            waypoint.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }
}
#endif
