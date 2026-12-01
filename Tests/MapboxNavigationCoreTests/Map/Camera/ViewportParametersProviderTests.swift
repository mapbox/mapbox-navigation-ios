import _MapboxNavigationTestHelpers
import CoreLocation
import MapboxDirections
@testable import MapboxNavigationCore
import MapboxNavigationNative_Private
import Turf
import XCTest

final class ViewportParametersProviderTests: XCTestCase {
    private let provider = ViewportParametersProvider()
    private let metersAccuracy = 0.5

    // ~111 m per 0.001 degrees of latitude.
    private static func coordinate(_ latitude: Double) -> CLLocationCoordinate2D {
        .init(latitude: latitude, longitude: 10)
    }

    private static func intersection(at latitude: Double) -> Intersection {
        .init(
            location: coordinate(latitude),
            headings: [0],
            approachIndex: 0,
            outletIndex: 0,
            outletIndexes: .init(integer: 0),
            approachLanes: nil,
            usableApproachLanes: nil,
            preferredApproachLanes: nil,
            laneValidIndications: nil
        )
    }

    private static func step(
        shape: [Double],
        intersections: [Double],
        maneuverType: ManeuverType = .turn
    ) -> RouteStep {
        var step = RouteStep(
            transportType: .automobile,
            maneuverLocation: coordinate(shape[0]),
            maneuverType: maneuverType,
            instructions: "",
            drivingSide: .right,
            distance: 100,
            expectedTravelTime: 10,
            intersections: intersections.map(intersection(at:))
        )
        step.shape = LineString(shape.map(coordinate))
        return step
    }

    /// 111 m, 222 m and 111 m segments.
    private static var regularStep: RouteStep {
        step(shape: [0, 0.001, 0.003, 0.004], intersections: [0.001, 0.003])
    }

    /// Every segment is shorter than the default minimum.
    private static var shortStep: RouteStep {
        step(shape: [0, 0.00009], intersections: [])
    }

    private static var singleCoordinateStep: RouteStep {
        step(shape: [0], intersections: [])
    }

    /// The duplicated intersection produces a zero-length segment.
    private static var zeroLengthSegmentStep: RouteStep {
        step(shape: [0, 0.002], intersections: [0.001, 0.001])
    }

    /// Appends the `arrive` step Navigation Native requires at the end of every leg; the tests only look at the
    /// steps before it.
    private static func leg(_ steps: [RouteStep]) -> RouteLeg {
        let end = steps.last?.shape?.coordinates.last?.latitude ?? 0
        return RouteLeg.mock(steps: steps + [step(shape: [end, end], intersections: [end], maneuverType: .arrive)])
    }

    private func makeProgress(
        route: Route,
        routeId: RouteId = .mock(),
        legIndex: Int = 0,
        stepIndex: Int = 0,
        nativeRoute: (any RouteInterface)?
    ) -> NavigationProgress {
        var legProgress = RouteLegProgress(leg: route.legs[legIndex])
        legProgress.stepIndex = stepIndex
        return NavigationProgress(
            route: route,
            routeId: routeId,
            nativeRoute: nativeRoute,
            currentLegProgress: legProgress,
            distanceTraveled: 0,
            fractionTraveled: 0,
            durationRemaining: 0,
            distanceRemaining: 0,
            legIndex: legIndex,
            shapeIndex: 0,
            waypoints: []
        )
    }

    private func makeProgress(steps: [RouteStep], withNativeRoute: Bool) -> NavigationProgress {
        let route = Route.mock(legs: [Self.leg(steps)])
        return makeProgress(route: route, nativeRoute: withNativeRoute ? RouteInterfaceMock(route: route) : nil)
    }

    private func density(enabled: Bool = true) -> IntersectionDensity {
        var density = IntersectionDensity()
        density.enabled = enabled
        return density
    }

    // MARK: - Fallback

    func testWithoutNativeRouteUsesSwiftComputation() {
        let progress = makeProgress(steps: [Self.regularStep], withNativeRoute: false)
        XCTAssertEqual(
            provider.lookaheadDistance(progress, intersectionDensity: density()),
            provider.swiftLookaheadDistance(progress, intersectionDensity: density())
        )
    }

    // MARK: - Parity

    func testMatchesSwiftComputationOnEveryStep() {
        let legs = [
            [Self.regularStep, Self.regularStep],
            [Self.step(shape: [0, 0.002], intersections: [0.0005]), Self.regularStep],
        ]
        let route = Route.mock(legs: legs.map(Self.leg))
        let nativeRoute = RouteInterfaceMock(route: route)
        let routeId = RouteId.mock()

        for enabled in [true, false] {
            for (legIndex, leg) in legs.enumerated() {
                for stepIndex in leg.indices {
                    let progress = makeProgress(
                        route: route,
                        routeId: routeId,
                        legIndex: legIndex,
                        stepIndex: stepIndex,
                        nativeRoute: nativeRoute
                    )
                    XCTAssertEqual(
                        provider.lookaheadDistance(progress, intersectionDensity: density(enabled: enabled)),
                        provider.swiftLookaheadDistance(progress, intersectionDensity: density(enabled: enabled)),
                        accuracy: metersAccuracy,
                        "enabled: \(enabled), leg: \(legIndex), step: \(stepIndex)"
                    )
                }
            }
        }
    }

    func testAverageDistanceMultiplierIsApplied() {
        var custom = density()
        custom.averageDistanceMultiplier = 2
        let progress = makeProgress(steps: [Self.regularStep], withNativeRoute: true)

        let defaultMultiplier = density().averageDistanceMultiplier
        XCTAssertEqual(
            provider.lookaheadDistance(progress, intersectionDensity: custom),
            provider.lookaheadDistance(progress, intersectionDensity: density()) * 2 / defaultMultiplier,
            accuracy: metersAccuracy
        )
    }

    func testRepeatedCallsReturnTheSameValue() {
        let progress = makeProgress(steps: [Self.regularStep], withNativeRoute: true)
        let first = provider.lookaheadDistance(progress, intersectionDensity: density())
        XCTAssertEqual(provider.lookaheadDistance(progress, intersectionDensity: density()), first)
    }

    // MARK: - Accepted differences from the Swift computation

    func testAllSegmentsFilteredFallsBackToMinimumInsteadOfNaN() {
        let progress = makeProgress(steps: [Self.shortStep], withNativeRoute: true)
        let density = density()

        XCTAssertTrue(provider.swiftLookaheadDistance(progress, intersectionDensity: density).isNaN)
        XCTAssertEqual(
            provider.lookaheadDistance(progress, intersectionDensity: density),
            density.minimumDistanceBetweenIntersections * density.averageDistanceMultiplier,
            accuracy: metersAccuracy
        )
    }

    func testSingleCoordinateStepReturnsMinimum() {
        let progress = makeProgress(steps: [Self.singleCoordinateStep], withNativeRoute: true)
        let density = density()

        XCTAssertNotEqual(
            provider.lookaheadDistance(progress, intersectionDensity: density),
            provider.swiftLookaheadDistance(progress, intersectionDensity: density)
        )
        XCTAssertEqual(
            provider.lookaheadDistance(progress, intersectionDensity: density),
            density.minimumDistanceBetweenIntersections * density.averageDistanceMultiplier,
            accuracy: metersAccuracy
        )
    }

    // MARK: - Disabled density

    /// The first intersection of a real step sits on its first coordinate, so most steps have a 0 m segment.
    func testDisabledDensityKeepsZeroLengthSegments() {
        let progress = makeProgress(steps: [Self.zeroLengthSegmentStep], withNativeRoute: true)
        let segment = 111.2

        // Segments are 111 m, 0 m and 111 m.
        XCTAssertEqual(
            provider.lookaheadDistance(progress, intersectionDensity: density(enabled: false)),
            segment * 2 / 3,
            accuracy: metersAccuracy
        )
    }
}
