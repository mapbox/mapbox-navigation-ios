import Foundation

extension RouteResponse {
    /// Thrown by ``nativeRouteObject(data:options:credentials:includesForeignMembers:)`` when this build of
    /// `MapboxDirections` has no native route object support.
    @_spi(MapboxInternal)
    public struct NativeRouteObjectUnavailableError: Error {}

    /// Builds a response holding exactly one route from the bytes of a Navigation Native route object
    /// (`DirectionsRouteContext`). Take `routes?.first`; never index it by the route's position in the original
    /// response.
    ///
    /// - Parameters:
    ///   - data: The bytes of `getDirectionsRouteContext().getData()`. The returned route reads from them for as
    ///     long as it is native-backed, and keeps them alive.
    ///   - includesForeignMembers: Mirrors `CodingUserInfoKey.includesForeignMembers`.
    @_spi(MapboxInternal)
    public static func nativeRouteObject(
        data: NSData,
        options: ResponseOptions,
        credentials: Credentials,
        includesForeignMembers: Bool = false
    ) throws -> RouteResponse {
// The NavNative binary is iOS-only, so the native path is absent from macOS builds.
#if canImport(MapboxNavigationNative)
        return try buildNativeRouteObject(
            data: data,
            options: options,
            credentials: credentials,
            includesForeignMembers: includesForeignMembers
        )
#else
        throw NativeRouteObjectUnavailableError()
#endif
    }
}
