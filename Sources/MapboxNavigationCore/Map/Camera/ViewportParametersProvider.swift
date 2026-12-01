import _MapboxNavigationHelpers
import CoreLocation
import Foundation
import MapboxDirections
import MapboxNavigationNative
@preconcurrency import MapboxNavigationNative_Private
import UIKit

struct ViewportParametersProvider: Sendable {
    private let intersectionDistancesCache = IntersectionDistancesCache()

    func parameters(
        with navigationLocation: NavigationLocation?,
        navigationHeading: NavigationHeading?,
        navigationProgress: NavigationProgress?,
        viewportPadding: UIEdgeInsets,
        options: NavigationViewportDataSourceOptions
    ) -> ViewportDataSourceState {
        if let navigationProgress {
            let intersectionDensity = options.followingCameraOptions.intersectionDensity
            let stepIndex = navigationProgress.currentLegProgress.stepIndex
            let nextStepIndex = min(stepIndex + 1, navigationProgress.currentLeg.steps.count - 1)

            var remainingCoordinatesOnRoute = navigationProgress.currentLegProgress.currentStepProgress
                .remainingStepCoordinates()
            navigationProgress.currentLeg.steps[nextStepIndex...]
                .lazy
                .compactMap { $0.shape?.coordinates }
                .forEach { stepCoordinates in
                    remainingCoordinatesOnRoute.append(contentsOf: stepCoordinates)
                }

            return .init(
                navigationLocation: navigationLocation,
                navigationHeading: navigationHeading,
                navigationState: .active(
                    .init(
                        coordinatesToManeuver: navigationProgress.currentLegProgress.currentStepProgress
                            .remainingStepCoordinates(),
                        lookaheadDistance: lookaheadDistance(
                            navigationProgress,
                            intersectionDensity: intersectionDensity
                        ),
                        currentLegStepIndex: navigationProgress.currentLegProgress.stepIndex,
                        currentLegSteps: navigationProgress.currentLeg.steps,
                        isRouteComplete: navigationProgress.routeIsComplete == true,
                        remainingCoordinatesOnRoute: remainingCoordinatesOnRoute,
                        transportType: navigationProgress.currentLegProgress.currentStep.transportType,
                        distanceRemainingOnStep: navigationProgress.currentLegProgress.currentStepProgress
                            .distanceRemaining
                    )
                ),
                viewportPadding: viewportPadding
            )
        } else {
            return .init(
                navigationLocation: navigationLocation,
                navigationState: .passive,
                viewportPadding: viewportPadding
            )
        }
    }

    /// Calculates lookahead distance based on current ``RouteProgress`` and ``IntersectionDensity`` coefficients.
    /// Lookahead distance value will be influenced by both ``IntersectionDensity.minimumDistanceBetweenIntersections``
    /// and ``IntersectionDensity.averageDistanceMultiplier``.
    /// - Parameters:
    ///   - routeProgress: Current `RouteProgress`
    ///   - intersectionDensity: Lookahead distance
    /// - Returns: The lookahead distance.
    // Internal rather than private so the internal `RouteParsingPerformanceTests` target can
    // measure it directly.
    func lookaheadDistance(
        _ navigationProgress: NavigationProgress,
        intersectionDensity: IntersectionDensity
    ) -> CLLocationDistance {
        // Navigation Native always drops segments no longer than the minimum, so it cannot reproduce the
        // unfiltered average: even with 0 it drops the 0 m segment at the start of nearly every step.
        if intersectionDensity.enabled,
           let nativeRoute = navigationProgress.nativeRoute.interface,
           let averageDistance = intersectionDistancesCache.averageDistances(
               routeId: navigationProgress.routeId,
               minimumDistance: intersectionDensity.minimumDistanceBetweenIntersections,
               load: { minimum in
                   Self.decodeIntersectionDistances(of: nativeRoute, minimumDistance: minimum)
               }
           )?[safe: navigationProgress.legIndex]?[safe: navigationProgress.currentLegProgress.stepIndex]
        {
            return averageDistance * Self.averageDistanceMultiplier(intersectionDensity)
        }
        return swiftLookaheadDistance(navigationProgress, intersectionDensity: intersectionDensity)
    }

    /// The Swift computation; used when no NavNative route is attached or intersection density is disabled.
    func swiftLookaheadDistance(
        _ navigationProgress: NavigationProgress,
        intersectionDensity: IntersectionDensity
    ) -> CLLocationDistance {
        let averageIntersectionDistances = navigationProgress.route.legs.map { leg -> [CLLocationDistance] in
            return leg.steps.map { step -> CLLocationDistance in
                if let firstStepCoordinate = step.shape?.coordinates.first,
                   let lastStepCoordinate = step.shape?.coordinates.last
                {
                    let intersectionLocations = [firstStepCoordinate] + (
                        step.intersections?.map(\.location) ?? []
                    ) +
                        [lastStepCoordinate]
                    let intersectionDistances = intersectionLocations[1...].enumerated()
                        .map { index, intersection -> CLLocationDistance in
                            return intersection.distance(to: intersectionLocations[index])
                        }
                    let filteredIntersectionDistances = intersectionDensity.enabled
                        ? intersectionDistances.filter { $0 > intersectionDensity.minimumDistanceBetweenIntersections }
                        : intersectionDistances
                    let averageIntersectionDistance = filteredIntersectionDistances
                        .reduce(0.0, +) / Double(filteredIntersectionDistances.count)
                    return averageIntersectionDistance
                }

                return 0.0
            }
        }

        let currentRouteLegIndex = navigationProgress.legIndex
        let currentRouteStepIndex = navigationProgress.currentLegProgress.stepIndex
        return averageIntersectionDistances[currentRouteLegIndex][currentRouteStepIndex] *
            Self.averageDistanceMultiplier(intersectionDensity)
    }

    private static func averageDistanceMultiplier(_ intersectionDensity: IntersectionDensity) -> Double {
        intersectionDensity.enabled ? intersectionDensity.averageDistanceMultiplier : 1.0
    }

    /// Returns `legs[steps[average distance]]`, or `nil` if the buffer is empty.
    private static func decodeIntersectionDistances(
        of route: any RouteInterface,
        minimumDistance: CLLocationDistance
    ) -> [[CLLocationDistance]]? {
        let data = route.getDirectionsRouteContext()
            .getIntersectionsDistancesForMinimumMeters(forIntersectionDensity: minimumDistance)
            .data as NSData
        guard data.length > 0 else { return nil }
        // `data` owns the bytes and outlives the table reads; the result is copied out.
        return withExtendedLifetime(data) {
            var buffer = ByteBuffer(
                assumingMemoryBound: UnsafeMutableRawPointer(mutating: data.bytes),
                capacity: data.length,
                allowReadingUnalignedBuffers: true
            )
            let root: NROroute_request_IntersectionDistances = getRoot(byteBuffer: &buffer)
            return (0..<root.legsCount).map { legIndex in
                root.legs(at: legIndex)?.steps ?? []
            }
        }
    }
}

/// Holds the decoded distances of the most recent route; the camera asks on every location update.
private final class IntersectionDistancesCache: @unchecked Sendable {
    private struct Key: Equatable {
        var routeId: RouteId
        var minimumDistance: CLLocationDistance
    }

    private let lock = NSLock()
    private var key: Key?
    private var distances: [[CLLocationDistance]]?

    func averageDistances(
        routeId: RouteId,
        minimumDistance: CLLocationDistance,
        load: (CLLocationDistance) -> [[CLLocationDistance]]?
    ) -> [[CLLocationDistance]]? {
        lock.lock()
        defer { lock.unlock() }
        let requested = Key(routeId: routeId, minimumDistance: minimumDistance)
        if key != requested {
            distances = load(minimumDistance)
            key = requested
        }
        return distances
    }
}
