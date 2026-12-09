import MapboxCommon_Private
import MapboxNavigationNative_Private

public class NativeRerouteControllerSpy: RerouteControllerInterface {
    public typealias RerouteCallback = (Expected<RerouteInfo, RerouteError>) -> Void

    public var cancelCalled = false
    public var setOptionsAdapterCalled = false

    public var passedRerouteUrl: String?
    public var passedRerouteCallback: RerouteCallback?
    public var passedRouteOptionsAdapter: RouteOptionsAdapter?

    public init() {}

    public func reroute(forUrl url: String, callback: @escaping RerouteCallback) {
        passedRerouteUrl = passedRouteOptionsAdapter?.modifyRouteRequestOptions(forUrl: url) ?? url
        passedRerouteCallback = callback
    }

    public func cancel() {
        cancelCalled = true
    }

    public func setOptionsAdapterForRouteRequest(_ routeRequestOptionsAdapter: (any RouteOptionsAdapter)?) {
        setOptionsAdapterCalled = true
        passedRouteOptionsAdapter = routeRequestOptionsAdapter
    }

    public var pauseReroutesCalled = false
    public var resumeReroutesCalled = false
    public var reroutesPausedValue = false

    public func pauseReroutes() {
        pauseReroutesCalled = true
        reroutesPausedValue = true
    }

    public func resumeReroutes() {
        resumeReroutesCalled = true
        reroutesPausedValue = false
    }

    public func reroutesPaused() -> Bool {
        reroutesPausedValue
    }
}
