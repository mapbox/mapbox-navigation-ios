#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case metadata
    case map
}

extension RouteResponse {
    /// Builds a response from the bytes of a Navigation Native route object (`NRODirectionsRouteContext`).
    ///
    /// The response holds exactly **one** route, as the decoded `RouteInterface.toJson()` output does: take
    /// `routes?.first` and never index it by the route's position in the original response.
    ///
    /// The mapping reproduces `RouteResponse.init(from:)` with `options` and `credentials` in `userInfo`. It also
    /// covers map matching: the context of a matching holds a directions-shaped response, which the JSON path
    /// decodes with `MatchOptions` in `userInfo` as well.
    ///
    /// - Parameters:
    ///   - data: The bytes of `getDirectionsRouteContext().getData()`. The returned route reads from them for as
    ///     long as it is `.native`, and keeps them alive.
    ///   - includesForeignMembers: Mirrors `CodingUserInfoKey.includesForeignMembers`. Pass `false` to leave all
    ///     `foreignMembers` empty, as the JSON path does without it.
    /// - Throws: If the buffer has no route, or a value cannot be represented by the models in the places where
    ///   `Decodable` fails as well.
    static func buildNativeRouteObject(
        data: NSData,
        options: ResponseOptions,
        credentials: Credentials,
        includesForeignMembers: Bool = false
    ) throws -> RouteResponse {
        guard let buffer = NROBuffer(data: data) else { throw NROBuildError.noRoute }
        // Generated tables point into `buffer` without owning it; `buffer` must outlive every read below.
        defer { withExtendedLifetime(buffer) {} }

        let directionsOptions: DirectionsOptions = switch options {
        case .route(let routeOptions):
            routeOptions
        case .match(let matchOptions):
            matchOptions
        }
        let context = NROBuildContext(options: directionsOptions, includesForeignMembers: includesForeignMembers)

        let root = buffer.root
        let rootBytes = root.unrecognizedProperties
        let rootMembers = root.hasUnrecognizedProperties ? FlexBuffers.jsonObject(rootBytes) : nil

        let waypoints = try refinedWaypoints(of: root, context: context)

        var route = try Route(nro: root.route, buffer: buffer, context: context)
        // Imbue the route's legs with the waypoints refined above, as `RouteResponse.init(from:)` does.
        route.legSeparators = waypoints.filter(\.separatesLegs)

        var refreshTTL: TimeInterval?
        if case .some(.some(.number(let ttl))) = rootMembers?[CodingKeys.refreshTTL.stringValue] {
            refreshTTL = ttl
        }

        var response = RouteResponse(
            httpResponse: nil,
            identifier: root.uuid,
            routes: [route],
            waypoints: waypoints,
            options: options,
            credentials: credentials,
            refreshTTL: refreshTTL
        )
        response.foreignMembers = context.foreignMembers(
            rootBytes,
            excluding: CodingKeys.self,
            adding: unmodeledMembers(of: root)
        )
        return response
    }

    /// Reproduces the waypoint post-processing of `RouteResponse.init(from:)`.
    private static func refinedWaypoints(
        of root: NRODirectionsRouteContext,
        context: NROBuildContext
    ) throws -> [Waypoint] {
        let optionsWaypoints = context.options.waypoints
        guard root.hasWaypoints else { return optionsWaypoints }

        let decodedWaypoints: [Waypoint] = try context.array(count: root.waypointsCount) { index in
            guard let waypoint = root.waypoints(at: index), !waypoint.isNull else { return nil }
            return try Waypoint(nro: waypoint, context: context)
        }

        // The response lists the same number of tracepoints as the waypoints in the request, whether or not a given
        // waypoint is leg-separating.
        var waypoints = zip(decodedWaypoints, optionsWaypoints).map { pair -> Waypoint in
            let (decodedWaypoint, waypointInOptions) = pair
            var waypoint = Waypoint(
                coordinate: decodedWaypoint.coordinate,
                coordinateAccuracy: waypointInOptions.coordinateAccuracy,
                name: waypointInOptions.name?.nonEmptyString ?? decodedWaypoint.name
            )
            waypoint.snappedDistance = decodedWaypoint.snappedDistance
            waypoint.targetCoordinate = waypointInOptions.targetCoordinate
            waypoint.heading = waypointInOptions.heading
            waypoint.headingAccuracy = waypointInOptions.headingAccuracy
            waypoint.separatesLegs = waypointInOptions.separatesLegs
            waypoint.allowsArrivingOnOppositeSide = waypointInOptions.allowsArrivingOnOppositeSide
            waypoint.timeZone = decodedWaypoint.timeZone
            waypoint.foreignMembers = decodedWaypoint.foreignMembers
            return waypoint
        }

        if waypoints.startIndex < waypoints.endIndex {
            waypoints[waypoints.startIndex].separatesLegs = true
        }
        let lastIndex = waypoints.endIndex - 1
        if waypoints.indices.contains(lastIndex) {
            waypoints[lastIndex].separatesLegs = true
        }
        return waypoints
    }

    private static func unmodeledMembers(of root: NRODirectionsRouteContext) -> JSONObject {
        var members = JSONObject()
        if let metadata = root.metadata {
            var object = FlexBuffers.jsonObject(metadata.unrecognizedProperties) ?? [:]
            if metadata.hasMap {
                var map = JSONObject()
                for index in 0..<metadata.mapCount {
                    if let entry = metadata.map(at: index), let key = entry.key, let value = entry.value {
                        map[key] = JSONValue.string(value)
                    }
                }
                object[NROKey.map.stringValue] = JSONValue.object(map)
            }
            members[NROKey.metadata.stringValue] = JSONValue.object(object)
        }
        return members
    }
}
#endif
