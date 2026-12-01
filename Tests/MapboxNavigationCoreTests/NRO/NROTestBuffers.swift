#if canImport(_MapboxDirectionsNRO)
import Foundation
import MapboxNavigationNative

/// Builds route object bytes with one leg by hand, so that tests control the table hashes, which Navigation Native
/// always fills in.
enum NROTestBuffers {
    static func routeContext(
        legHash: UInt64,
        routeHash: UInt64 = 0,
        segmentDistances: [Double],
        steps: [(hash: UInt64, name: String)] = [],
        stepDrivingSide: NRODrivingSide? = .right_
    ) -> NSData {
        var builder = FlatBufferBuilder()
        let stepOffsets = steps.map { step in
            let maneuver = NROStepManeuver.createStepManeuver(
                &builder,
                location: NROCoordinate(longitude: 47.2, latitude: 9.5)
            )
            let name = builder.create(string: step.name)
            return NROLegStep.createLegStep(
                &builder,
                hash: step.hash,
                distance: 10,
                duration: 1,
                nameOffset: name,
                mode: .driving,
                maneuverOffset: maneuver,
                drivingSide: stepDrivingSide
            )
        }
        let stepsVector = steps.isEmpty ? Offset() : builder.createVector(ofOffsets: stepOffsets)
        let distances = builder.createVector(segmentDistances)
        let annotation = NROLegAnnotation.createLegAnnotation(&builder, distanceVectorOffset: distances)
        let summary = builder.create(string: "leg")
        let leg = NRORouteLeg.createRouteLeg(
            &builder,
            hash: legHash,
            distance: 10,
            duration: 5,
            summaryOffset: summary,
            stepsVectorOffset: stepsVector,
            annotationOffset: annotation
        )
        let legs = builder.createVector(ofOffsets: [leg])
        let route = NRODirectionsRoute.createDirectionsRoute(
            &builder,
            hash: routeHash,
            distance: 10,
            duration: 5,
            legsVectorOffset: legs
        )
        let code = builder.create(string: "Ok")
        let root = NRODirectionsRouteContext.createDirectionsRouteContext(
            &builder,
            codeOffset: code,
            routeOffset: route
        )
        builder.finish(offset: root)
        let bytes = builder.sizedByteArray
        return NSData(bytes: bytes, length: bytes.count)
    }
}
#endif
