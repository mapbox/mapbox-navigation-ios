#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case externalId = "external_id"
}

extension Waypoint {
    /// Reproduces `Waypoint.init(from:)`. The response-level post-processing happens in `RouteResponse`.
    init(nro waypoint: NRODirectionsWaypoint, context: NROBuildContext) throws {
        let location = try context.require(waypoint.location, CodingKeys.coordinate)
        self.coordinate = LocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        self.name = waypoint.name.flatMap { $0.isEmpty ? nil : $0 }
        self.snappedDistance = waypoint.distance

        // `layer`, `time_zone` and the snapping flags are not schema fields.
        if waypoint.hasUnrecognizedProperties, let members = FlexBuffers.jsonObject(waypoint.unrecognizedProperties) {
            if case .some(.some(.number(let layer))) = members[CodingKeys.layer.stringValue] {
                self.layer = Int(layer)
            }
            if case .some(.some(let value)) = members[CodingKeys.timeZone.stringValue] {
                self.timeZone = context.decode(TimeZoneInformation.self, from: value)
            }
            if case .some(.some(.boolean(let flag))) = members[CodingKeys.allowsSnappingToClosedRoad.stringValue] {
                self.allowsSnappingToClosedRoad = flag
            }
            if case .some(.some(.boolean(let flag))) =
                members[CodingKeys.allowsSnappingToStaticallyClosedRoad.stringValue]
            {
                self.allowsSnappingToStaticallyClosedRoad = flag
            }
        }

        var unmodeled = JSONObject()
        if let externalId = waypoint.externalId {
            unmodeled[NROKey.externalId.stringValue] = JSONValue.string(externalId)
        }
        self.foreignMembers = context.foreignMembers(
            waypoint.unrecognizedProperties,
            excluding: CodingKeys.self,
            adding: unmodeled
        )
    }
}
#endif
