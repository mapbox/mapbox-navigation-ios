#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case routeIndex
    case confidence
    case weight
    case weightTypical = "weight_typical"
    case weightName = "weight_name"
}

extension Route {
    /// Reproduces `Route.init(from:)`, including `legs.populate(waypoints:)`. Deferred fields are read from `buffer`
    /// on first access.
    init(nro route: NRODirectionsRoute, buffer: NROBuffer, context: NROBuildContext) throws {
        var legs: [RouteLeg] = try context.array(count: route.legsCount) { index in
            try route.legs(at: index).map {
                try RouteLeg(nro: $0, buffer: buffer, index: Int(index), context: context)
            }
        }
        legs.populate(waypoints: context.options.legSeparators)

        self.init(
            deferred: .native(NativeRoute(route: route, buffer: buffer, context: context)),
            legs: legs,
            distance: route.distance,
            expectedTravelTime: route.duration,
            typicalTravelTime: route.durationTypical
        )

        self.speechLocale = route.voiceLocale.map { Locale(identifier: $0) }
        self.responseContainsSpeechLocale = route.voiceLocale != nil
    }

    static func nroShape(_ route: NRODirectionsRoute, context: NROBuildContext) -> LineString? {
        context.lineString(
            count: route.geometryNumericCount,
            stringIsPresent: route.geometry != nil,
            at: { route.geometryNumeric(at: $0) }
        )
    }

    static func nroTollPrices(
        _ route: NRODirectionsRoute,
        context: NROBuildContext
    ) throws -> [TollPrice]? {
        guard route.hasTollCosts else { return nil }
        var prices: [TollPrice] = []
        for index in 0..<route.tollCostsCount {
            guard let cost = route.tollCosts(at: index) else { continue }
            try prices.append(contentsOf: TollPrice.prices(nro: cost, context: context))
        }
        return prices
    }

    static func nroForeignMembers(
        _ route: NRODirectionsRoute,
        context: NROBuildContext
    ) -> JSONObject {
        context.foreignMembers(
            route.unrecognizedProperties,
            excluding: CodingKeys.self,
            adding: unmodeledMembers(of: route)
        )
    }

    private static func unmodeledMembers(of route: NRODirectionsRoute) -> JSONObject {
        var members = JSONObject()
        if let value = route.originalRouteIndex {
            members[NROKey.routeIndex.stringValue] = JSONValue.string(value)
        }
        if let value = route.confidence {
            members[NROKey.confidence.stringValue] = JSONValue.number(value)
        }
        if let value = route.weight {
            members[NROKey.weight.stringValue] = JSONValue.number(value)
        }
        if let value = route.weightTypical {
            members[NROKey.weightTypical.stringValue] = JSONValue.number(value)
        }
        if let value = route.weightName {
            members[NROKey.weightName.stringValue] = JSONValue.string(value)
        }
        return members
    }
}
#endif
