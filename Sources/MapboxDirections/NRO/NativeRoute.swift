#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

/// Deferred fields of a `Route`, read from `buffer` on first access and cached.
final class NativeRoute: RouteNativeDeferredFields, @unchecked Sendable {
    /// `route` points into `buffer` without owning it; this reference keeps the bytes alive.
    private let buffer: NROBuffer
    private let route: NRODirectionsRoute
    private let context: NROBuildContext

    private struct Cache {
        var shape: LineString??
        var tollPrices: [TollPrice]??
        var foreignMembers: JSONObject?
    }

    private let lock = NSLock()
    private var cache = Cache()

    init(route: NRODirectionsRoute, buffer: NROBuffer, context: NROBuildContext) {
        self.route = route
        self.buffer = buffer
        self.context = context
    }

    var shape: LineString? {
        cached(\.shape) { Route.nroShape(route, context: context) }
    }

    var tollPrices: [TollPrice]? {
        cached(\.tollPrices) { try? Route.nroTollPrices(route, context: context) }
    }

    var foreignMembers: JSONObject {
        cached(\.foreignMembers) { Route.nroForeignMembers(route, context: context) }
    }

    func materialize() -> Route.DeferredFields {
        Route.DeferredFields(shape: shape, tollPrices: tollPrices, foreignMembers: foreignMembers)
    }

    /// One route per buffer, so the same buffer is the same route.
    func isKnownEqual(to other: any RouteNativeDeferredFields) -> Bool {
        guard let other = other as? NativeRoute else { return false }
        if buffer.isSameBuffer(as: other.buffer) { return true }
        let hash = route.hash
        return hash != 0 && hash == other.route.hash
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
