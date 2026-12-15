import _MapboxNavigationHelpers
import Foundation
@preconcurrency import MapboxNavigationNative_Private

enum RouteRefreshResult: @unchecked Sendable {
    case mainRoute(RouteInterface)
    case alternativeRoute(alternative: RouteAlternative)
}

class NavigatorRouteRefreshObserver: RouteRefreshObserver, @unchecked Sendable {
    typealias RefreshCallback = (String) -> RouteRefreshResult?
    private var refreshCallback: RefreshCallback

    init(refreshCallback: @escaping RefreshCallback) {
        self.refreshCallback = refreshCallback
    }

    func onRouteRefreshAnnotationsUpdated(
        for routeIdentifier: RouteIdentifier,
        routeRefreshResponse: String,
        legIndex: UInt32,
        routeGeometryIndex: UInt32,
        routerOrigin: RouterOrigin
    ) {
        postRefreshedRoutes(for: routeIdentifier, legIndex: legIndex)
    }

    func onRouteRefreshCancelled(for routeIdentifier: RouteIdentifier) {
        let userInfo: [NativeNavigator.NotificationUserInfoKey: any Sendable] = [
            .refreshRequestIdKey: routeIdentifier.toRouteIdString(),
        ]
        onMainAsync {
            NotificationCenter.default.post(name: .routeRefreshDidCancelRefresh, object: nil, userInfo: userInfo)
        }
    }

    func onRouteRefreshStarted(for routeIdentifier: RouteIdentifier) {
        let userInfo: [NativeNavigator.NotificationUserInfoKey: any Sendable] = [
            .refreshRequestIdKey: routeIdentifier.toRouteIdString(),
        ]
        onMainAsync {
            NotificationCenter.default.post(name: .routeRefreshDidStartRefresh, object: nil, userInfo: userInfo)
        }
    }

    func onRouteRefreshIncidentsCleared(for routeIdentifier: RouteIdentifier, incidentIds: [String]) {
        postRefreshedRoutes(for: routeIdentifier, legIndex: nil)
    }

    func onRouteRefreshFailed(for routeIdentifier: RouteIdentifier, error: RouteRefreshError) {
        let userInfo: [NativeNavigator.NotificationUserInfoKey: any Sendable] = [
            .refreshRequestErrorKey: error,
            .refreshRequestIdKey: routeIdentifier.toRouteIdString(),
        ]
        onMainAsync {
            NotificationCenter.default.post(name: .routeRefreshDidFailRefresh, object: nil, userInfo: userInfo)
        }
    }

    // The per-route callbacks above still deliver every refresh to the SDK.
    func onRouteRefreshPass(for pass: RouteRefreshPass) {}

    /// Reports the native routes as refreshed. Without a leg index only the route-level data is updated.
    private func postRefreshedRoutes(for routeIdentifier: RouteIdentifier, legIndex: UInt32?) {
        let routeId = routeIdentifier.toRouteIdString()
        guard let routeRefreshResult = refreshCallback(routeId) else {
            return
        }

        var userInfo: [NativeNavigator.NotificationUserInfoKey: any Sendable] = [
            .refreshRequestIdKey: routeId,
            .refreshedRoutesResultKey: routeRefreshResult,
        ]
        if let legIndex {
            userInfo[.legIndexKey] = legIndex
        }

        onMainAsync {
            NotificationCenter.default.post(
                name: .routeRefreshDidUpdateAnnotations,
                object: nil,
                userInfo: userInfo
            )
        }
    }
}
