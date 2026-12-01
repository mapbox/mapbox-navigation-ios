import _MapboxNavigationHelpers
import Foundation
@_spi(MapboxInternal) import MapboxDirections
@preconcurrency import MapboxNavigationNative_Private

/// Turns a NavNative `RouteInterface` into a `RouteResponse`.
struct RouteResponseConverterClient: Sendable {
    /// Selects the native route object path. Set from ``CoreConfig/nativeRouteObject``.
    var nativeRouteObject: Bool

    var convert: @Sendable (
        _ route: any RouteInterface,
        _ requestOptions: ResponseOptions,
        _ nativeRouteObject: Bool
    ) async throws -> RouteResponse

    func callAsFunction(
        _ route: any RouteInterface,
        _ requestOptions: ResponseOptions
    ) async throws -> RouteResponse {
        try await convert(route, requestOptions, nativeRouteObject)
    }
}

extension RouteResponseConverterClient {
    static var liveValue: RouteResponseConverterClient {
        Self(
            nativeRouteObject: false,
            convert: { route, requestOptions, nativeRouteObject in
                if nativeRouteObject {
                    return try await route.convertViaNativeRouteObject(requestOptions)
                }
                return try await route.convertViaJson(requestOptions)
            }
        )
    }
}

extension RouteInterface {
    /// Builds the response from the route's `DirectionsRouteContext` flatbuffer.
    ///
    /// The contract is the one of ``convertViaJson(_:)``: the response contains exactly one route.
    fileprivate func convertViaNativeRouteObject(_ requestOptions: ResponseOptions) async throws -> RouteResponse {
        guard let requestURL = URL(string: getRequestUri()) else {
            Log.error(
                "Couldn't extract the request URI to parse `RouteInterface` into `RouteResponse`",
                category: .navigation
            )
            throw NavigationRoutesError.noRequestData
        }

        let data = getDirectionsRouteContext().getData().data as NSData

        do {
            return try RouteResponse.nativeRouteObject(
                data: data,
                options: requestOptions,
                credentials: Credentials(requestURL: requestURL)
            )
        } catch {
            Log.error(
                "Couldn't build `RouteResponse` from the native route object of route \(getRouteId()) "
                    + "with error: \(error)",
                category: .navigation
            )
            throw NavigationRoutesError.encodingError(underlyingError: error)
        }
    }

    /// Decodes the receiver's ``RouteInterface/toJson()`` output into a `RouteResponse`.
    ///
    /// - important: The returned response contains **exactly one** route — the receiver. Take
    /// `routes?.first`; never index it by ``RouteInterface/getRouteIndex()``, which refers to the receiver's
    /// position in the original, multi-route response.
    fileprivate func convertViaJson(_ requestOptions: ResponseOptions) async throws -> RouteResponse {
        guard let requestURL = URL(string: getRequestUri()) else {
            Log.error(
                "Couldn't extract the request URI to parse `RouteInterface` into `RouteResponse`",
                category: .navigation
            )
            throw NavigationRoutesError.noRequestData
        }

        // `toJson()` returns an empty payload when the native side fails to compose the single-route
        // response — that is the only failure signal it offers, so detect it here instead of letting
        // `JSONDecoder` fail with an opaque "unexpected end of input".
        let jsonData = toJson().data
        guard !jsonData.isEmpty else {
            Log.error(
                "`RouteInterface.toJson()` produced an empty response for route \(getRouteId())",
                category: .navigation
            )
            throw NavigationRoutesError.encodingError(underlyingError: nil)
        }

        let credentials = Credentials(requestURL: requestURL)
        let decoder = JSONDecoder()
        switch requestOptions {
        case .route(let routeOptions):
            decoder.userInfo[.options] = routeOptions
        case .match(let matchOptions):
            decoder.userInfo[.options] = matchOptions
        }
        decoder.userInfo[.credentials] = credentials

        do {
            return try decoder.decode(RouteResponse.self, from: jsonData)
        } catch {
            Log.error(
                "Couldn't parse `RouteInterface` into `RouteResponse` with error: \(error)",
                category: .navigation
            )
            throw NavigationRoutesError.encodingError(underlyingError: error)
        }
    }
}
