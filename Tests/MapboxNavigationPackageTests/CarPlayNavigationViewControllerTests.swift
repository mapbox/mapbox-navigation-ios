import CarPlay
import CarPlayTestHelper
@testable import MapboxNavigationCore
import MapboxNavigationNative_Private
@testable import MapboxNavigationUIKit
import TestHelper
import XCTest

class CarPlayNavigationViewControllerTests: TestCase {
    class MapTemplateMock: CPMapTemplate, @unchecked Sendable {
        var travelEstimates: CPTravelEstimates?
        var navigationSession: CPNavigationSession!

        override func update(
            _ estimates: CPTravelEstimates,
            for trip: CPTrip,
            with timeRemainingColor: CPTimeRemainingColor
        ) {
            travelEstimates = estimates
        }

        override func startNavigationSession(for trip: CPTrip) -> CPNavigationSession {
            return navigationSession
        }
    }

    @MainActor
    func testTravelEstimates() async {
        let routeOptions = NavigationRouteOptions(coordinates: [
            CLLocationCoordinate2D(latitude: 9.519172, longitude: 47.210823),
            CLLocationCoordinate2D(latitude: 9.52222, longitude: 47.214268),
            CLLocationCoordinate2D(latitude: 47.212326, longitude: 9.512569),
        ])
        let routes = await Fixture.navigationRoutes(from: "multileg-route", options: routeOptions)

        let mapTemplateMock = MapTemplateMock()
        let navigationSession = CPNavigationSessionFake(maneuvers: [CPManeuver()])
        mapTemplateMock.navigationSession = navigationSession

        let interfaceController = FakeCPInterfaceController(context: #function)

        let carPlayManager = CarPlayManager(
            navigationProvider: navigationProvider,
            carPlayNavigationViewControllerClass: CarPlayNavigationViewControllerTestable.self
        )

        let core = navigationProvider.mapboxNavigation
        let carPlayNavigationViewController = CarPlayNavigationViewController(
            accessToken: .mockedAccessToken,
            core: core,
            mapTemplate: mapTemplateMock,
            interfaceController: interfaceController,
            manager: carPlayManager,
            styles: nil,
            navigationRoutes: routes
        )
        core.tripSession().startActiveGuidance(with: routes, startLegIndex: 0)
        await navigationProvider.navigator()._statusProcessor.updateMapMatching(status: newNavigationStatus)

        let routeProgress = RouteProgress(
            navigationRoutes: routes,
            waypoints: routeOptions.waypoints,
            congestionConfiguration: .default
        )
        let trip = CPTrip(
            origin: MKMapItem(),
            destination: MKMapItem(),
            routeChoices: []
        )
        carPlayNavigationViewController.startNavigationSession(for: trip)

        carPlayNavigationViewController.progressDidChange(routeProgress)

        let distanceRemaining = Measurement(distance: routeProgress.distanceRemaining).localized()
        let expectedTravelEstimates = CPTravelEstimates(
            distanceRemaining: distanceRemaining,
            timeRemaining: routeProgress.durationRemaining
        )
        let actualTravelEstimates = mapTemplateMock.travelEstimates

        XCTAssertEqual(
            actualTravelEstimates?.distanceRemaining.value,
            expectedTravelEstimates.distanceRemaining.value,
            "Remaining distances should be equal."
        )
        XCTAssertEqual(
            actualTravelEstimates?.timeRemaining,
            expectedTravelEstimates.timeRemaining,
            "Remaining times should be equal."
        )
    }

    func testSameInstructionRefreshesWhenAppearanceChanges() {
        XCTAssertTrue(
            CarPlayNavigationViewController.shouldRefreshManeuvers(
                instructionChanged: false,
                renderedStyle: .light,
                interfaceStyle: .dark
            )
        )
        XCTAssertTrue(
            CarPlayNavigationViewController.shouldRefreshManeuvers(
                instructionChanged: false,
                renderedStyle: .dark,
                interfaceStyle: .light
            )
        )
        XCTAssertFalse(
            CarPlayNavigationViewController.shouldRefreshManeuvers(
                instructionChanged: false,
                renderedStyle: .dark,
                interfaceStyle: .dark
            )
        )
        XCTAssertTrue(
            CarPlayNavigationViewController.shouldRefreshManeuvers(
                instructionChanged: true,
                renderedStyle: .light,
                interfaceStyle: .light
            )
        )
    }

    // MARK: Guidance appearance

    @MainActor
    func testInitialLightAppearance() async {
        let (viewController, mapTemplate) = await makeLoadedViewController(headUnitContentStyle: .light)

        assertGuidanceAppearance(of: mapTemplate, is: .light)
        XCTAssertEqual(viewController.styleManager?.currentStyleType, .day)
    }

    @MainActor
    func testInitialDarkAppearance() async {
        let (viewController, mapTemplate) = await makeLoadedViewController(headUnitContentStyle: .dark)

        assertGuidanceAppearance(of: mapTemplate, is: .dark)
        XCTAssertEqual(viewController.styleManager?.currentStyleType, .night)
    }

    @MainActor
    func testContentStyleChangesUpdateGuidanceAppearance() async {
        let (viewController, mapTemplate) = await makeLoadedViewController(headUnitContentStyle: .light)

        changeContentStyle(of: viewController, to: .dark)
        assertGuidanceAppearance(of: mapTemplate, is: .dark)

        changeContentStyle(of: viewController, to: .light)
        assertGuidanceAppearance(of: mapTemplate, is: .light)
    }

    @MainActor
    func testTunnelEntryAndExitRestoreHeadUnitAppearance() async {
        let (viewController, mapTemplate) = await makeLoadedViewController(headUnitContentStyle: .light)
        let tunnel = TunnelStub()
        viewController.tunnelAuthority = tunnel.authority

        tunnel.isInTunnel = true
        updateTunnelState(of: viewController)
        assertGuidanceAppearance(of: mapTemplate, is: .dark)

        tunnel.isInTunnel = false
        updateTunnelState(of: viewController)
        assertGuidanceAppearance(of: mapTemplate, is: .light)
        XCTAssertEqual(viewController.styleManager?.currentStyleType, .day)
    }

    @MainActor
    func testContentStyleChangeInsideTunnelKeepsTunnelAppearanceUntilExit() async {
        let (viewController, mapTemplate) = await makeLoadedViewController(headUnitContentStyle: .dark)
        let tunnel = TunnelStub()
        viewController.tunnelAuthority = tunnel.authority

        tunnel.isInTunnel = true
        updateTunnelState(of: viewController)

        changeContentStyle(of: viewController, to: .light)
        assertGuidanceAppearance(of: mapTemplate, is: .dark)
        XCTAssertEqual(viewController.styleManager?.currentStyleType, .night)

        tunnel.isInTunnel = false
        updateTunnelState(of: viewController)
        assertGuidanceAppearance(of: mapTemplate, is: .light)
        XCTAssertEqual(viewController.styleManager?.currentStyleType, .day)
    }

    @MainActor
    func testContentStyleChangeInsideTunnelAppliesWhenTunnelStyleIsDisabled() async {
        let (viewController, mapTemplate) = await makeLoadedViewController(headUnitContentStyle: .light)
        let tunnel = TunnelStub()
        viewController.tunnelAuthority = tunnel.authority
        viewController.usesNightStyleWhileInTunnel = false

        tunnel.isInTunnel = true
        updateTunnelState(of: viewController)
        assertGuidanceAppearance(of: mapTemplate, is: .light)

        changeContentStyle(of: viewController, to: .dark)
        assertGuidanceAppearance(of: mapTemplate, is: .dark)
    }

    // MARK: Helpers

    private final class TunnelStub {
        var isInTunnel = false

        var authority: TunnelAuthority {
            TunnelAuthority(isInTunnel: { [unowned self] _, _ in isInTunnel })
        }
    }

    private var guidanceRouteOptions: NavigationRouteOptions {
        NavigationRouteOptions(coordinates: [
            CLLocationCoordinate2D(latitude: 37.764793, longitude: -122.463161),
            CLLocationCoordinate2D(latitude: 34.054081, longitude: -118.243412),
        ])
    }

    private var guidanceRoutes: NavigationRoutes!

    @MainActor
    private func makeLoadedViewController(
        headUnitContentStyle: CPContentStyle
    ) async -> (CarPlayNavigationViewController, CPMapTemplate) {
        guidanceRoutes = await Fixture.navigationRoutes(
            from: "route-with-banner-instructions",
            options: guidanceRouteOptions
        )
        let mapTemplate = CPMapTemplate()
        let viewController = CarPlayNavigationViewController(
            accessToken: .mockedAccessToken,
            core: navigationProvider.mapboxNavigation,
            mapTemplate: mapTemplate,
            interfaceController: FakeCPInterfaceController(context: #function),
            manager: CarPlayManager(navigationProvider: navigationProvider),
            styles: nil,
            navigationRoutes: guidanceRoutes
        )
        viewController.headUnitContentStyle = headUnitContentStyle
        viewController.loadViewIfNeeded()
        viewController.viewWillAppear(false)
        return (viewController, mapTemplate)
    }

    @MainActor
    private func changeContentStyle(of viewController: CarPlayNavigationViewController, to style: CPContentStyle) {
        viewController.sessionConfiguration(viewController.sessionConfiguration, contentStyleChanged: style)
    }

    @MainActor
    private func updateTunnelState(of viewController: CarPlayNavigationViewController) {
        let routeProgress = RouteProgress(
            navigationRoutes: guidanceRoutes,
            waypoints: guidanceRouteOptions.waypoints,
            congestionConfiguration: .default
        )
        viewController.checkTunnelState(
            at: CLLocation(latitude: 37.764793, longitude: -122.463161),
            along: routeProgress
        )
    }

    private func assertGuidanceAppearance(
        of mapTemplate: CPMapTemplate,
        is style: UIUserInterfaceStyle,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let traits = UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceIdiom: .carPlay),
            UITraitCollection(userInterfaceStyle: style),
        ])
        XCTAssertEqual(
            mapTemplate.guidanceBackgroundColor.rgba,
            UIColor.systemBackground.resolvedColor(with: traits).rgba,
            "guidanceBackgroundColor should match the \(style == .dark ? "dark" : "light") appearance.",
            file: file,
            line: line
        )
        XCTAssertEqual(mapTemplate.tripEstimateStyle, style == .dark ? .dark : .light, file: file, line: line)
    }

    var newNavigationStatus: NavigationStatus {
        let location = CLLocation(latitude: 9.519172, longitude: 47.210823)
        return TestNavigationStatusProvider.createNavigationStatus(location: location)
    }
}

extension UIColor {
    fileprivate var rgba: [CGFloat] {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha]
    }
}
