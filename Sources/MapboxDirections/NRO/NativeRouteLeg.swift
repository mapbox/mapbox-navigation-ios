#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

/// Deferred fields of a `RouteLeg`, read from `buffer` on first access and cached.
final class NativeRouteLeg: RouteLegNativeDeferredFields, @unchecked Sendable {
    /// `leg` points into `buffer` without owning it; this reference keeps the bytes alive.
    private let buffer: NROBuffer
    private let leg: NRORouteLeg
    private let context: NROBuildContext

    /// Position in the route's `legs` vector; with the buffer it identifies the table.
    private let index: Int

    // Built in `init` so that a step Swift cannot model fails the route, as on the JSON path. Deferring them
    // would turn that error into an empty `steps`, which `RouteLegProgress` does not survive. Steps read only
    // their scalars here, so this stays cheap.
    let steps: [RouteStep]
    let administrativeRegions: [AdministrativeRegion]?

    private struct Cache {
        var segmentDistances: [Turf.LocationDistance]??
        var expectedSegmentTravelTimes: [TimeInterval]??
        var segmentSpeeds: [LocationSpeed]??
        var segmentCongestionLevels: [CongestionLevel]??
        var segmentNumericCongestionLevels: [NumericCongestionLevel?]??
        var segmentMaximumSpeedLimits: [Measurement<UnitSpeed>?]??
        var closures: [RouteLeg.Closure]??
        var trafficTendencies: [TrafficTendency]??
        var incidents: [Incident]??
        var notifications: [RouteNotification]??
        var viaWaypoints: [SilentWaypoint]??
        var foreignMembers: JSONObject?
        var attributesForeignMembers: JSONObject?
    }

    private let lock = NSLock()
    private var cache = Cache()

    init(leg: NRORouteLeg, buffer: NROBuffer, index: Int, context: NROBuildContext) throws {
        self.leg = leg
        self.buffer = buffer
        self.index = index
        self.context = context
        let administrativeRegions = try RouteLeg.nroAdministrativeRegions(leg, context: context)
        self.administrativeRegions = administrativeRegions
        self.steps = try RouteLeg.nroSteps(
            leg,
            buffer: buffer,
            legIndex: index,
            administrativeRegions: administrativeRegions,
            context: context
        )
    }

    var segmentDistances: [Turf.LocationDistance]? {
        cached(\.segmentDistances) { RouteLeg.nroSegmentDistances(leg.annotation) }
    }

    var expectedSegmentTravelTimes: [TimeInterval]? {
        cached(\.expectedSegmentTravelTimes) { RouteLeg.nroExpectedSegmentTravelTimes(leg.annotation) }
    }

    var segmentSpeeds: [LocationSpeed]? {
        cached(\.segmentSpeeds) { RouteLeg.nroSegmentSpeeds(leg.annotation) }
    }

    var segmentCongestionLevels: [CongestionLevel]? {
        cached(\.segmentCongestionLevels) { try? RouteLeg.nroSegmentCongestionLevels(leg.annotation) }
    }

    var segmentNumericCongestionLevels: [NumericCongestionLevel?]? {
        cached(\.segmentNumericCongestionLevels) { RouteLeg.nroSegmentNumericCongestionLevels(leg.annotation) }
    }

    var segmentMaximumSpeedLimits: [Measurement<UnitSpeed>?]? {
        cached(\.segmentMaximumSpeedLimits) {
            try? RouteLeg.nroSegmentMaximumSpeedLimits(leg.annotation, context: context)
        }
    }

    var closures: [RouteLeg.Closure]? {
        cached(\.closures) { try? RouteLeg.nroClosures(leg, context: context) }
    }

    var trafficTendencies: [TrafficTendency]? {
        cached(\.trafficTendencies) { try? RouteLeg.nroTrafficTendencies(leg.annotation) }
    }

    var incidents: [Incident]? {
        cached(\.incidents) { try? RouteLeg.nroIncidents(leg, context: context) }
    }

    var notifications: [RouteNotification]? {
        cached(\.notifications) { try? RouteLeg.nroNotifications(leg, context: context) }
    }

    var viaWaypoints: [SilentWaypoint]? {
        cached(\.viaWaypoints) { RouteLeg.nroViaWaypoints(leg, context: context) }
    }

    var foreignMembers: JSONObject {
        cached(\.foreignMembers) { RouteLeg.nroForeignMembers(leg, context: context) }
    }

    var attributesForeignMembers: JSONObject {
        cached(\.attributesForeignMembers) { RouteLeg.nroAttributesForeignMembers(leg.annotation, context: context) }
    }

    func materialize() -> RouteLeg.DeferredFields {
        RouteLeg.DeferredFields(
            steps: steps,
            segmentDistances: segmentDistances,
            expectedSegmentTravelTimes: expectedSegmentTravelTimes,
            segmentSpeeds: segmentSpeeds,
            segmentCongestionLevels: segmentCongestionLevels,
            segmentNumericCongestionLevels: segmentNumericCongestionLevels,
            segmentMaximumSpeedLimits: segmentMaximumSpeedLimits,
            closures: closures,
            trafficTendencies: trafficTendencies,
            administrativeRegions: administrativeRegions,
            incidents: incidents,
            notifications: notifications,
            viaWaypoints: viaWaypoints,
            foreignMembers: foreignMembers,
            attributesForeignMembers: attributesForeignMembers
        )
    }

    func isKnownEqual(to other: any RouteLegNativeDeferredFields) -> Bool {
        guard let other = other as? NativeRouteLeg else { return false }
        if buffer.isSameBuffer(as: other.buffer), index == other.index { return true }
        let hash = leg.hash
        return hash != 0 && hash == other.leg.hash
    }

    private func cached<T>(_ path: WritableKeyPath<Cache, T?>, _ build: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        if let value = cache[keyPath: path] { return value }
        let value = build()
        cache[keyPath: path] = value
        return value
    }
}
#endif
