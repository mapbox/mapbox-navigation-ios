#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

/// Deferred fields of a `RouteStep`, read from `buffer` on first access and cached.
final class NativeRouteStep: RouteStepNativeDeferredFields, @unchecked Sendable {
    /// `step` points into `buffer` without owning it; this reference keeps the bytes alive.
    private let buffer: NROBuffer
    private let step: NROLegStep
    private let context: NROBuildContext

    /// Position in the buffer: the leg's index in the route and this step's index in the leg.
    private let legIndex: Int
    private let index: Int

    /// Resolves `Intersection.regionCode`. It is not part of the step's table, so equal tables alone do not
    /// imply equal intersections.
    private let administrativeRegions: [AdministrativeRegion]?
    private let drivingSide: DrivingSide
    private let isRound: Bool

    private struct Cache {
        var shape: LineString??
        var intersections: RouteStep.NROIntersections?
        var spoken: [SpokenInstruction]??
        var visual: [VisualInstructionBanner]??
        var road: RouteStep.NRORoad?
        var foreignMembers: JSONObject?
        var maneuverForeignMembers: JSONObject?
    }

    private let lock = NSLock()
    private var cache = Cache()

    init(
        step: NROLegStep,
        buffer: NROBuffer,
        legIndex: Int,
        index: Int,
        administrativeRegions: [AdministrativeRegion]?,
        drivingSide: DrivingSide,
        isRound: Bool,
        context: NROBuildContext
    ) {
        self.step = step
        self.buffer = buffer
        self.legIndex = legIndex
        self.index = index
        self.administrativeRegions = administrativeRegions
        self.drivingSide = drivingSide
        self.isRound = isRound
        self.context = context
    }

    var shape: LineString? {
        cached(\.shape) { RouteStep.nroShape(step, context: context) }
    }

    var shapeCoordinateCount: Int? {
        lock.lock()
        let built = cache.shape
        lock.unlock()
        if let built { return built?.coordinates.count }
        return RouteStep.nroShapeCoordinateCount(step, context: context)
    }

    var intersections: [Intersection]? { intersectionFields.intersections }

    var administrativeAreaContainerByIntersection: [Int?]? {
        intersectionFields.administrativeAreaContainerByIntersection
    }

    var segmentIndicesByIntersection: [Int?]? { intersectionFields.segmentIndicesByIntersection }

    var instructionsSpokenAlongStep: [SpokenInstruction]? {
        cached(\.spoken) { try? RouteStep.nroSpokenInstructions(step, context: context) }
    }

    var instructionsDisplayedAlongStep: [VisualInstructionBanner]? {
        cached(\.visual) { try? RouteStep.nroVisualInstructions(step, drivingSide: drivingSide, context: context) }
    }

    var exitCodes: [String]? { road.exitCodes }
    var exitNames: [String]? { road.exitNames }
    var phoneticExitNames: [String]? { road.phoneticExitNames }
    var names: [String]? { road.names }
    var phoneticNames: [String]? { road.phoneticNames }
    var codes: [String]? { road.codes }
    var destinationCodes: [String]? { road.destinationCodes }
    var destinations: [String]? { road.destinations }

    var foreignMembers: JSONObject {
        cached(\.foreignMembers) { RouteStep.nroForeignMembers(step, context: context) }
    }

    var maneuverForeignMembers: JSONObject {
        cached(\.maneuverForeignMembers) { RouteStep.nroManeuverForeignMembers(step, context: context) }
    }

    func materialize() -> RouteStep.DeferredFields {
        let intersectionFields = intersectionFields
        let road = road
        return RouteStep.DeferredFields(
            shape: shape,
            intersections: intersectionFields.intersections,
            administrativeAreaContainerByIntersection: intersectionFields.administrativeAreaContainerByIntersection,
            segmentIndicesByIntersection: intersectionFields.segmentIndicesByIntersection,
            instructionsSpokenAlongStep: instructionsSpokenAlongStep,
            instructionsDisplayedAlongStep: instructionsDisplayedAlongStep,
            exitCodes: road.exitCodes,
            exitNames: road.exitNames,
            phoneticExitNames: road.phoneticExitNames,
            names: road.names,
            phoneticNames: road.phoneticNames,
            codes: road.codes,
            destinationCodes: road.destinationCodes,
            destinations: road.destinations,
            foreignMembers: foreignMembers,
            maneuverForeignMembers: maneuverForeignMembers
        )
    }

    func isKnownEqual(to other: any RouteStepNativeDeferredFields) -> Bool {
        guard let other = other as? NativeRouteStep, administrativeRegions == other.administrativeRegions else {
            return false
        }
        if buffer.isSameBuffer(as: other.buffer), legIndex == other.legIndex, index == other.index { return true }
        let hash = step.hash
        return hash != 0 && hash == other.step.hash
    }

    private var intersectionFields: RouteStep.NROIntersections {
        cached(\.intersections) {
            (try? RouteStep.nroIntersections(step, administrativeRegions: administrativeRegions, context: context))
                ?? RouteStep.NROIntersections()
        }
    }

    private var road: RouteStep.NRORoad {
        cached(\.road) { RouteStep.nroRoad(step, isRound: isRound) }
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
