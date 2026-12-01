import Foundation
@testable import MapboxNavigationCore

extension RouteResponseConverterClient {
    /// The live converter, with native mode taken from `MAPBOX_NAV_NATIVE_ROUTE_OBJECT`.
    public static var testDefaultValue: RouteResponseConverterClient {
        var client = RouteResponseConverterClient.liveValue
        client.nativeRouteObject = ProcessInfo.processInfo.environment[nativeRouteObjectEnvironmentKey] == "1"
        return client
    }

    static let nativeRouteObjectEnvironmentKey = "MAPBOX_NAV_NATIVE_ROUTE_OBJECT"

    public static func applyTestDefault() {
        MapboxNavigationCore.Environment.set(\.routeResponseConverterClient, testDefaultValue)
    }
}
