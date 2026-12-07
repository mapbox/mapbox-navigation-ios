import _MapboxNavigationHelpers
@testable import _MapboxNavigationTestHelpers
import MapboxCommon_Private.MBXExpected
import MapboxDirections
@testable import MapboxNavigationNative_Private
@_spi(MapboxInternal) @testable import MapboxNavigationCore
import XCTest

final class MapboxNavigatorOperationsDelegateTests: TestCase {
    override func setUp() {
        super.setUp()
        Environment.switchEnvironment(to: .test)
    }

    override func tearDown() {
        Environment.switchEnvironment(to: .live)
        super.tearDown()
    }

    func testNavigationRoutesFromRouteInterfacesBuildsPrimary() async throws {
        let mainRoute = Route.mock(legs: [.mock(name: "main")])
        let primary = RouteInterfaceMock(route: mainRoute)

        var routeParserClient = RouteParserClient.testValue
        routeParserClient.createRoutesData = { primaryRoute, _ in
            RoutesDataMock.mock(primaryRoute: primaryRoute)
        }
        Environment.set(\.routeParserClient, routeParserClient)

        let navigationRoutes = try await NavigationRoutes(routeInterfaces: [primary])

        XCTAssertEqual(navigationRoutes.mainRoute.route.description, "main")
        XCTAssertTrue(navigationRoutes.alternativeRoutes.isEmpty)
    }

    @MainActor
    func testStartActiveGuidanceDoesNotRestartRoutesTheAppStartedDuringParsing() async throws {
        let primary = RouteInterfaceMock(route: .mock(legs: [.mock(name: "main")]))
        var routeParserClient = RouteParserClient.testValue
        routeParserClient.createRoutesData = { primaryRoute, _ in
            RoutesDataMock.mock(primaryRoute: primaryRoute)
        }
        Environment.set(\.routeParserClient, routeParserClient)
        let appRoutes = try await NavigationRoutes(routeInterfaces: [primary])

        let coreNavigator = CoreNavigatorMock()
        coreNavigator.holdsSetRoutesCompletions = true
        let navigator = makeNavigator(with: coreNavigator)
        let delegate = MapboxNavigatorOperationsDelegate { navigator }

        // The app starts guidance on the same routes while the delegate is parsing them. Starting guidance parses the
        // routes as well, so only the first call, the delegate's, triggers it.
        let appStartedGuidance = UnfairLocked(false)
        routeParserClient.createRoutesData = { primaryRoute, _ in
            let isDelegateParsing = appStartedGuidance.mutate { started in
                defer { started = true }
                return !started
            }
            guard isDelegateParsing else {
                return RoutesDataMock.mock(primaryRoute: primaryRoute)
            }
            let startGuidance = {
                MainActor.assumeIsolated {
                    navigator.startActiveGuidance(with: appRoutes, startLegIndex: 0)
                }
            }
            if Thread.isMainThread {
                startGuidance()
            } else {
                DispatchQueue.main.sync(execute: startGuidance)
            }
            return RoutesDataMock.mock(primaryRoute: primaryRoute)
        }
        Environment.set(\.routeParserClient, routeParserClient)

        let answered = expectation(description: "the delegate answered")
        delegate.startActiveGuidance(forRoutes: [primary], initialLegIndex: 0) { result in
            XCTAssertTrue(result.isValue(), "Guidance is already running on these routes, so the start must succeed.")
            answered.fulfill()
        }
        await fulfillment(of: [answered], timeout: 5)

        XCTAssertEqual(
            coreNavigator.heldSetRoutesCompletions.count,
            1,
            "Only the app's start may reach the native navigator."
        )
        XCTAssertEqual(navigator.currentNavigationRoutes?.mainRoute.routeId.rawValue, primary.getRouteId())
    }

    @MainActor
    private func makeNavigator(with coreNavigator: CoreNavigatorMock) -> MapboxNavigator {
        MapboxNavigator(configuration: .init(
            navigator: coreNavigator,
            routeParserType: RouteParser.self,
            locationClient: .mockLocationClient(
                locationPublisher: locationPublisher.eraseToAnyPublisher(),
                state: MockLocationClientState()
            ),
            alternativesAcceptionPolicy: coreConfig.routingConfig.alternativeRoutesDetectionConfig?.acceptionPolicy,
            billingHandler: coreConfig.__customBillingHandler!(),
            multilegAdvancing: coreConfig.multilegAdvancing,
            prefersOnlineRoute: coreConfig.routingConfig.prefersOnlineRoute,
            disableBackgroundTrackingLocation: coreConfig.disableBackgroundTrackingLocation,
            fasterRouteController: nil,
            electronicHorizonConfig: nil,
            congestionConfig: .default,
            movementMonitor: .init()
        ))
    }

    func testNavigationRoutesFromEmptyRouteInterfacesThrows() async {
        do {
            _ = try await NavigationRoutes(routeInterfaces: [])
            XCTFail("Expected NavigationRoutes to reject an empty route list")
        } catch {
            XCTAssertTrue(error is NavigationRoutesError)
        }
    }
}
