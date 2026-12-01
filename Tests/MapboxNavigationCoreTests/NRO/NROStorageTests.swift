#if canImport(_MapboxDirectionsNRO)
@testable import _MapboxNavigationTestHelpers
import CoreLocation
import Foundation
@_spi(ExperimentalMapboxAPI) @_spi(MapboxInternal) import MapboxDirections
import MapboxNavigationNative_Private
@_spi(MapboxInternal) @testable import MapboxNavigationCore
import Turf
import XCTest

/// The `.native` / `.plain` deferred fields of `Route`, `RouteLeg` and `RouteStep`.
final class NROStorageTests: TestCase {
    private let coordinates = [
        CLLocationCoordinate2D(latitude: 9.5, longitude: 47.2),
        CLLocationCoordinate2D(latitude: 9.6, longitude: 47.3),
        CLLocationCoordinate2D(latitude: 9.7, longitude: 47.4),
    ]

    override func setUp() {
        super.setUp()
        Environment.switchEnvironment(to: .test)
        var client = RouteResponseConverterClient.liveValue
        client.nativeRouteObject = true
        Environment.set(\.routeResponseConverterClient, client)
    }

    override func tearDown() {
        Environment.switchEnvironment(to: .live)
        super.tearDown()
    }

    // MARK: - Construction

    func testNativeRoutesStayNativeAfterNavigationRoutesConstruction() async throws {
        let navigationRoutes = try await makeNavigationRoutes()

        let routes = [navigationRoutes.mainRoute.route] + navigationRoutes.alternativeRoutes.map(\.route)
        XCTAssertEqual(routes.count, 2)
        for route in routes {
            XCTAssertTrue(route.isNativeBacked)
            XCTAssertFalse(route.legs.isEmpty)
            XCTAssertTrue(route.legs.allSatisfy(\.isNativeBacked))
        }
    }

    func testNativeStepsStayNativeAfterNavigationRoutesConstruction() async throws {
        let navigationRoutes = try await makeNavigationRoutes()

        let routes = [navigationRoutes.mainRoute.route] + navigationRoutes.alternativeRoutes.map(\.route)
        XCTAssertEqual(routes.count, 2)
        for route in routes {
            let steps = route.legs.flatMap(\.steps)
            XCTAssertFalse(steps.isEmpty)
            XCTAssertTrue(steps.allSatisfy(\.isNativeBacked))
        }
    }

    /// Navigation Native accepts a step without `driving_side`; Swift does not, and neither does the JSON path.
    func testStepSwiftCannotModelFailsTheRoute() {
        let data = NROTestBuffers.routeContext(
            legHash: 0,
            segmentDistances: [1],
            steps: [(hash: 0, name: "step")],
            stepDrivingSide: nil
        )
        XCTAssertThrowsError(try route(from: data))
    }

    func testRefreshingRouteKeepsStepsNative() async throws {
        let progress = try RouteProgress(
            navigationRoutes: await makeNavigationRoutes(),
            waypoints: [],
            congestionConfiguration: .default
        )

        let refreshed = try progress.refreshingRoute(
            with: await makeNavigationRoutes(),
            refreshedMainLegIndex: 0,
            congestionConfiguration: .default
        )

        let steps = refreshed.route.legs.flatMap(\.steps)
        XCTAssertFalse(steps.isEmpty)
        XCTAssertTrue(steps.allSatisfy(\.isNativeBacked))
        XCTAssertTrue(refreshed.currentLeg.steps.allSatisfy(\.isNativeBacked))
    }

    func testEditingStoredPropertiesKeepsNodesNative() throws {
        var route = try makeNativeRoute()
        let waypoints = coordinates.map { Waypoint(coordinate: $0) }

        route.legs.populate(waypoints: waypoints)
        route.legSeparators = waypoints
        route.legs[0].roadCameras = []
        route.distance += 1
        route.fetchStartDate = Date()
        // Reading builds the steps, including their region codes; it must not materialize the deferred fields.
        _ = route.legs.flatMap(\.steps)
        _ = route.legs.map(\.segmentRangesByStep)

        XCTAssertTrue(route.isNativeBacked)
        XCTAssertTrue(route.legs.allSatisfy(\.isNativeBacked))
        XCTAssertEqual(route.legSeparators.count, route.legs.count + 1)
    }

    // MARK: - Copy on write

    func testWritingDeferredFieldOnCopyLeavesOriginalNative() throws {
        let original = try makeNativeRoute()
        let originalSteps = original.legs[0].steps

        var copy = original
        copy.tollPrices = []
        XCTAssertFalse(copy.isNativeBacked)
        XCTAssertTrue(original.isNativeBacked)
        XCTAssertTrue(copy.legs.allSatisfy(\.isNativeBacked), "legs are separate nodes")

        var legCopy = original.legs[0]
        legCopy.closures = []
        XCTAssertFalse(legCopy.isNativeBacked)
        XCTAssertTrue(original.legs[0].isNativeBacked)
        XCTAssertEqual(legCopy.steps, originalSteps)
        XCTAssertEqual(legCopy.closures, [])
    }

    func testWritingDeferredFieldOnStepCopyLeavesOriginalAndSiblingsNative() throws {
        let route = try makeNativeRoute()
        let steps = route.legs[0].steps
        XCTAssertGreaterThan(steps.count, 1)
        let originalShape = steps[0].shape

        var copy = steps[0]
        let replacement = LineString(coordinates)
        copy.shape = replacement
        XCTAssertFalse(copy.isNativeBacked)
        XCTAssertEqual(copy.shape, replacement)
        XCTAssertEqual(copy.intersections, steps[0].intersections, "other deferred fields survive materialization")

        XCTAssertTrue(steps[0].isNativeBacked)
        XCTAssertEqual(steps[0].shape, originalShape)
        XCTAssertTrue(steps.dropFirst().allSatisfy(\.isNativeBacked))
        XCTAssertTrue(route.legs[0].steps.allSatisfy(\.isNativeBacked), "the leg still serves native steps")
    }

    func testWritingDeferredFieldOnLegCopyLeavesSiblingLegsNative() throws {
        let original = try makeNativeRoute()
        XCTAssertEqual(original.legs.count, 2)

        var copy = original
        copy.legs[0].closures = []

        XCTAssertFalse(copy.legs[0].isNativeBacked)
        XCTAssertTrue(copy.legs[1].isNativeBacked)
        XCTAssertTrue(copy.isNativeBacked, "the route's own deferred fields are a separate node")
        XCTAssertTrue(original.legs.allSatisfy(\.isNativeBacked))
        XCTAssertTrue(original.legs.flatMap(\.steps).allSatisfy(\.isNativeBacked))
    }

    func testWritingStoredPropertiesOnCopyDoesNotMaterialize() throws {
        let original = try makeNativeRoute()
        let waypoints = coordinates.map { Waypoint(coordinate: $0, name: "copy") }
        let originalSource = original.legs[0].source

        var copy = original
        copy.legSeparators = waypoints
        copy.legs[0].roadCameras = []
        copy.legs[1].destination = Waypoint(coordinate: coordinates[0], name: "elsewhere")

        XCTAssertTrue(copy.isNativeBacked)
        XCTAssertTrue(copy.legs.allSatisfy(\.isNativeBacked))
        XCTAssertTrue(copy.legs.flatMap(\.steps).allSatisfy(\.isNativeBacked))
        XCTAssertEqual(copy.legs[0].source?.name, "copy")
        XCTAssertEqual(original.legs[0].source, originalSource, "the original keeps its own endpoints")
        XCTAssertNil(original.legs[0].roadCameras)

        // `Intersection.regionCode` is applied while the leg builds its steps; reading it must not materialize.
        for (legIndex, leg) in copy.legs.enumerated() {
            for (stepIndex, step) in leg.steps.enumerated() {
                for (intersectionIndex, intersection) in (step.intersections ?? []).enumerated() {
                    XCTAssertEqual(
                        intersection.regionCode,
                        leg.regionCode(atStepIndex: stepIndex, intersectionIndex: intersectionIndex),
                        "leg \(legIndex)"
                    )
                }
            }
        }
        XCTAssertTrue(copy.legs.flatMap(\.steps).allSatisfy(\.isNativeBacked))
    }

    func testMaterializationIsLossless() throws {
        let original = try makeNativeRoute(includesForeignMembers: true)
        let expected = RouteSnapshot(original)

        var routeCopy = original
        routeCopy.tollPrices = original.tollPrices
        XCTAssertFalse(routeCopy.isNativeBacked)
        XCTAssertEqual(RouteSnapshot(routeCopy), expected)

        var legCopy = original.legs[0]
        legCopy.closures = original.legs[0].closures
        XCTAssertFalse(legCopy.isNativeBacked)
        XCTAssertEqual(LegSnapshot(legCopy), LegSnapshot(original.legs[0]))

        let step = try XCTUnwrap(original.legs[0].steps.first)
        var stepCopy = step
        stepCopy.shape = step.shape
        XCTAssertFalse(stepCopy.isNativeBacked)
        XCTAssertEqual(StepSnapshot(stepCopy), StepSnapshot(step))

        // Foreign members written on a copy stay on the copy.
        stepCopy.foreignMembers = ["written": .boolean(true)]
        XCTAssertNotEqual(step.foreignMembers, stepCopy.foreignMembers)
        XCTAssertEqual(StepSnapshot(step), StepSnapshot(original.legs[0].steps[0]))
    }

    func testLegCopiesShareSegmentRangesSafely() throws {
        let original = try makeNativeRoute().legs[0]

        var copy = original
        copy.closures = []
        XCTAssertFalse(copy.isNativeBacked)

        // The copy fills the cache first; the original, still native, reads what the copy stored.
        let fromCopy = copy.segmentRangesByStep
        let fromOriginal = original.segmentRangesByStep
        XCTAssertEqual(fromCopy, fromOriginal)
        XCTAssertEqual(fromOriginal.count, original.steps.count)
        let expectedLengths = original.steps.map { step in
            step.maneuverType == .arrive ? 0 : max((step.shape?.coordinates.count ?? 0) - 1, 0)
        }
        XCTAssertEqual(fromOriginal.map(\.count), expectedLengths)
        XCTAssertTrue(original.isNativeBacked)
    }

    // MARK: - Concurrency

    func testConcurrentReadsOfDeferredFieldsAgreeAndStayNative() throws {
        let expected = try RouteSnapshot(makeNativeRoute(includesForeignMembers: true))

        for _ in 0..<10 {
            // A fresh route per round, so that the first read of every field is the contended one.
            let route = try makeNativeRoute(includesForeignMembers: true)
            let snapshots = Collector<RouteSnapshot>()
            DispatchQueue.concurrentPerform(iterations: 32) { _ in
                snapshots.append(RouteSnapshot(route))
            }

            XCTAssertEqual(snapshots.values.count, 32)
            XCTAssertTrue(snapshots.values.allSatisfy { $0 == expected })
            XCTAssertTrue(route.isNativeBacked)
            XCTAssertTrue(route.legs.allSatisfy(\.isNativeBacked))
            XCTAssertTrue(route.legs.flatMap(\.steps).allSatisfy(\.isNativeBacked))
        }
    }

    func testWritingScalarOnStepKeepsItNative() throws {
        var step = try XCTUnwrap(makeNativeRoute().legs[0].steps.first)

        step.expectedTravelTime += 1
        step.exitIndex = 3

        XCTAssertTrue(step.isNativeBacked)
    }

    // MARK: - Equality

    func testNativeAndPlainNodesOfTheSameRouteAreEqual() throws {
        let native = try makeNativeRoute()

        var plain = native
        plain.shape = native.shape
        plain.legs = native.legs.map { leg in
            var copy = leg
            copy.closures = leg.closures
            return copy
        }

        XCTAssertFalse(plain.isNativeBacked)
        XCTAssertTrue(plain.legs.allSatisfy { !$0.isNativeBacked })
        XCTAssertEqual(plain, native)
        XCTAssertEqual(native, plain)

        plain.legs[0].segmentDistances = [1, 2, 3]
        XCTAssertNotEqual(plain, native)
    }

    func testNativeAndPlainStepsAreEqual() throws {
        let native = try XCTUnwrap(makeNativeRoute().legs[0].steps.first)

        var plain = native
        plain.shape = native.shape
        XCTAssertFalse(plain.isNativeBacked)
        XCTAssertEqual(plain, native)
        XCTAssertEqual(native, plain)

        plain.shape = LineString(coordinates)
        XCTAssertNotEqual(plain, native)

        var other = native
        other.expectedTravelTime += 1
        XCTAssertTrue(other.isNativeBacked)
        XCTAssertNotEqual(other, native)
    }

    func testZeroStepHashNeverProvesEquality() throws {
        let lhs = try makeRoute(steps: [(hash: 0, name: "alpha")])
        let same = try makeRoute(steps: [(hash: 0, name: "alpha")])
        let different = try makeRoute(steps: [(hash: 0, name: "beta")])

        let step = try XCTUnwrap(lhs.legs[0].steps.first)
        XCTAssertTrue(step.isNativeBacked)
        XCTAssertEqual(step, try XCTUnwrap(same.legs[0].steps.first))
        XCTAssertNotEqual(step, try XCTUnwrap(different.legs[0].steps.first))
        XCTAssertNotEqual(lhs, different)
    }

    func testEqualNonZeroStepHashesShortCircuitFieldComparison() throws {
        // The names differ on purpose: only the hash can make these equal.
        let lhs = try makeRoute(steps: [(hash: 7, name: "alpha")])
        let rhs = try makeRoute(steps: [(hash: 7, name: "beta")])
        let other = try makeRoute(steps: [(hash: 8, name: "beta")])

        XCTAssertEqual(lhs.legs[0].steps, rhs.legs[0].steps)
        XCTAssertNotEqual(lhs.legs[0].steps, other.legs[0].steps)
    }

    func testStepScalarsAreComparedEvenWhenHashesMatch() throws {
        let lhs = try makeRoute(steps: [(hash: 7, name: "alpha")]).legs[0].steps[0]
        var rhs = lhs
        rhs.expectedTravelTime += 1

        XCTAssertTrue(rhs.isNativeBacked)
        XCTAssertNotEqual(lhs, rhs)
    }

    func testZeroHashNeverProvesEquality() throws {
        let lhs = try makeRoute(legHash: 0, segmentDistances: [1, 2])
        let same = try makeRoute(legHash: 0, segmentDistances: [1, 2])
        let different = try makeRoute(legHash: 0, segmentDistances: [1, 3])

        XCTAssertTrue(lhs.legs[0].isNativeBacked)
        XCTAssertEqual(lhs, same)
        XCTAssertNotEqual(lhs, different)
    }

    func testEqualNonZeroHashesShortCircuitFieldComparison() throws {
        // The contents differ on purpose: only the hash can make these equal.
        let lhs = try makeRoute(legHash: 7, segmentDistances: [1, 2])
        let rhs = try makeRoute(legHash: 7, segmentDistances: [1, 3])
        let other = try makeRoute(legHash: 8, segmentDistances: [1, 3])

        XCTAssertEqual(lhs, rhs)
        XCTAssertNotEqual(lhs, other)
    }

    func testStoredPropertiesAreComparedEvenWhenHashesMatch() throws {
        let lhs = try makeRoute(legHash: 7, segmentDistances: [1, 2])
        var rhs = lhs
        rhs.legs[0].source = Waypoint(coordinate: coordinates[0], name: "elsewhere")

        XCTAssertTrue(rhs.legs[0].isNativeBacked)
        XCTAssertNotEqual(lhs, rhs)
    }

    // MARK: - Shape coordinate count

    func testShapeCoordinateCountMatchesShape() throws {
        let route = try makeNativeRoute()
        let steps = route.legs.flatMap(\.steps)
        XCTAssertFalse(steps.isEmpty)

        // Counted before `shape` is read, so that the answer comes from the buffer.
        let counts = steps.map(\.shapeCoordinateCount)
        XCTAssertEqual(counts, steps.map { $0.shape?.coordinates.count })
        XCTAssertEqual(steps.map(\.shapeCoordinateCount), counts, "unchanged once the shape is cached")

        var plain = steps[0]
        plain.shape = LineString(coordinates)
        XCTAssertEqual(plain.shapeCoordinateCount, coordinates.count)
        plain.shape = nil
        XCTAssertNil(plain.shapeCoordinateCount)
        plain.shape = LineString([])
        XCTAssertEqual(plain.shapeCoordinateCount, 0)
    }

    // MARK: - Helpers

    private func makeNavigationRoutes() async throws -> NavigationRoutes {
        let mainRoute = Route.mock(legs: [.mock(name: "first"), .mock(name: "second")])
        let alternative = Route.mock(legs: [.mock(name: "alternative")])
        let routesData = RoutesDataMock.mock(
            primaryRoute: RouteInterfaceMock(route: mainRoute),
            alternativeRoutes: [RouteInterfaceMock(mainRoute: mainRoute, alternativeRoute: alternative, routeIndex: 1)]
        )
        return try await NavigationRoutes(routesData: routesData)
    }

    private var options: RouteOptions {
        RouteOptions(coordinates: coordinates)
    }

    private func makeNativeRoute(includesForeignMembers: Bool = false) throws -> Route {
        let interface = RouteInterfaceMock(route: .mock(legs: [.mock(name: "first"), .mock(name: "second")]))
        let data = interface.getDirectionsRouteContext().getData().data as NSData
        return try route(from: data, includesForeignMembers: includesForeignMembers)
    }

    private func makeRoute(legHash: UInt64, segmentDistances: [Double]) throws -> Route {
        try route(from: NROTestBuffers.routeContext(legHash: legHash, segmentDistances: segmentDistances))
    }

    /// The leg hash stays 0 so that equality has to look at the steps.
    private func makeRoute(steps: [(hash: UInt64, name: String)]) throws -> Route {
        try route(from: NROTestBuffers.routeContext(legHash: 0, segmentDistances: [1], steps: steps))
    }

    private func route(from data: NSData, includesForeignMembers: Bool = false) throws -> Route {
        let response = try RouteResponse.nativeRouteObject(
            data: data,
            options: .route(options),
            credentials: .mock(),
            includesForeignMembers: includesForeignMembers
        )
        let route = try XCTUnwrap(response.routes?.first)
        XCTAssertTrue(route.isNativeBacked)
        return route
    }
}

// MARK: - Snapshots

private final class Collector<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Value] = []

    func append(_ value: Value) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(value)
    }

    var values: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// Every deferred field, read one by one. Comparing the nodes themselves would not do: two views of the same
/// native node are "known equal" without reading anything.
private struct RouteSnapshot: Equatable {
    let shape: LineString?
    let tollPrices: [TollPrice]?
    let foreignMembers: JSONObject
    let legs: [LegSnapshot]

    init(_ route: Route) {
        self.shape = route.shape
        self.tollPrices = route.tollPrices
        self.foreignMembers = route.foreignMembers
        self.legs = route.legs.map(LegSnapshot.init)
    }
}

private struct LegSnapshot: Equatable {
    let steps: [StepSnapshot]
    let segmentRangesByStep: [Range<Int>]
    let segmentDistances: [Turf.LocationDistance]?
    let expectedSegmentTravelTimes: [TimeInterval]?
    let segmentSpeeds: [LocationSpeed]?
    let segmentCongestionLevels: [CongestionLevel]?
    let segmentNumericCongestionLevels: [NumericCongestionLevel?]?
    let segmentMaximumSpeedLimits: [Measurement<UnitSpeed>?]?
    let closures: [RouteLeg.Closure]?
    let trafficTendencies: [TrafficTendency]?
    let administrativeRegions: [AdministrativeRegion]?
    let incidents: [Incident]?
    let notifications: [RouteNotification]?
    let viaWaypoints: [SilentWaypoint]?
    let foreignMembers: JSONObject
    let attributesForeignMembers: JSONObject

    init(_ leg: RouteLeg) {
        self.steps = leg.steps.map(StepSnapshot.init)
        self.segmentRangesByStep = leg.segmentRangesByStep
        self.segmentDistances = leg.segmentDistances
        self.expectedSegmentTravelTimes = leg.expectedSegmentTravelTimes
        self.segmentSpeeds = leg.segmentSpeeds
        self.segmentCongestionLevels = leg.segmentCongestionLevels
        self.segmentNumericCongestionLevels = leg.segmentNumericCongestionLevels
        self.segmentMaximumSpeedLimits = leg.segmentMaximumSpeedLimits
        self.closures = leg.closures
        self.trafficTendencies = leg.trafficTendencies
        self.administrativeRegions = leg.administrativeRegions
        self.incidents = leg.incidents
        self.notifications = leg.notifications
        self.viaWaypoints = leg.viaWaypoints
        self.foreignMembers = leg.foreignMembers
        self.attributesForeignMembers = leg.attributesForeignMembers
    }
}

private struct StepSnapshot: Equatable {
    let shape: LineString?
    let shapeCoordinateCount: Int?
    let intersections: [Intersection]?
    let administrativeAreaContainerByIntersection: [Int?]?
    let segmentIndicesByIntersection: [Int?]?
    let instructionsSpokenAlongStep: [SpokenInstruction]?
    let instructionsDisplayedAlongStep: [VisualInstructionBanner]?
    let road: [[String]?]
    let foreignMembers: JSONObject
    let maneuverForeignMembers: JSONObject

    init(_ step: RouteStep) {
        self.shape = step.shape
        self.shapeCoordinateCount = step.shapeCoordinateCount
        self.intersections = step.intersections
        self.administrativeAreaContainerByIntersection = step.administrativeAreaContainerByIntersection
        self.segmentIndicesByIntersection = step.segmentIndicesByIntersection
        self.instructionsSpokenAlongStep = step.instructionsSpokenAlongStep
        self.instructionsDisplayedAlongStep = step.instructionsDisplayedAlongStep
        self.road = [
            step.exitCodes, step.exitNames, step.phoneticExitNames, step.names, step.phoneticNames, step.codes,
            step.destinationCodes, step.destinations,
        ]
        self.foreignMembers = step.foreignMembers
        self.maneuverForeignMembers = step.maneuverForeignMembers
    }
}
#endif
