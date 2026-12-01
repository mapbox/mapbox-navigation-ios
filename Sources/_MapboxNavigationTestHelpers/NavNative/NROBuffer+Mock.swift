#if canImport(_MapboxDirectionsNRO)
import _MapboxDirectionsNRO
import Foundation
import MapboxDirections

extension NROBuffer {
    /// Builds an `NROBuffer` for `route` by parsing its mocked Directions response in Navigation Native.
    public static func mock(route: Route = .mock(), routeIndex: Int = 0) -> NROBuffer {
        let interface = RouteInterfaceMock(route: route, routeIndex: routeIndex)
        let data = interface.getDirectionsRouteContext().getData().data as NSData
        return NROBuffer(data: data)!
    }

    /// Builds an `NROBuffer` from a Directions response JSON fixture.
    public static func fixture(responseJson: Data, routeIndex: Int = 0) -> NROBuffer {
        let interface = RouteInterfaceMock(routeIndex: UInt32(routeIndex), responseJsonRef: .init(data: responseJson))
        let data = interface.getDirectionsRouteContext().getData().data as NSData
        return NROBuffer(data: data)!
    }
}
#endif
