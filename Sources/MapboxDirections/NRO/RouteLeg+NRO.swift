#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case freeflowSpeed = "freeflow_speed"
    case currentSpeed = "current_speed"
}

extension RouteLeg {
    /// `source` and `destination` stay `nil`: `populate(waypoints:)` and `legSeparators` set them afterwards.
    ///
    /// Only stored properties are read here; deferred fields are read from `buffer` on first access.
    init(
        nro leg: NRORouteLeg,
        buffer: NROBuffer,
        index: Int,
        context: NROBuildContext
    ) throws {
        try self.init(
            deferred: .native(NativeRouteLeg(leg: leg, buffer: buffer, index: index, context: context)),
            name: context.require(leg.summary, CodingKeys.name),
            distance: context.require(leg.distance, CodingKeys.distance),
            expectedTravelTime: context.require(leg.duration, CodingKeys.expectedTravelTime),
            typicalTravelTime: leg.durationTypical,
            profileIdentifier: context.options.profileIdentifier
        )

        // `road_cameras` is not a schema field, so it only exists in the unrecognized properties. It is read
        // here because `roadCameras` is a stored property.
        if leg.hasUnrecognizedProperties,
           let members = FlexBuffers.jsonObject(leg.unrecognizedProperties),
           case .array(let cameras)? = members[CodingKeys.roadCameras.stringValue] ?? nil
        {
            self.roadCameras = context.decode([RoadCamera].self, from: .array(cameras))
        }
    }

    // MARK: Deferred fields

    static func nroAdministrativeRegions(
        _ leg: NRORouteLeg,
        context: NROBuildContext
    ) throws -> [AdministrativeRegion]? {
        guard leg.hasAdmins else { return nil }
        return try context.array(count: leg.adminsCount) { index in
            try leg.admins(at: index).map { try AdministrativeRegion(nro: $0, context: context) }
        }
    }

    /// The steps are native-backed: only their scalars are read here.
    static func nroSteps(
        _ leg: NRORouteLeg,
        buffer: NROBuffer,
        legIndex: Int,
        administrativeRegions: [AdministrativeRegion]?,
        context: NROBuildContext
    ) throws -> [RouteStep] {
        try context.array(count: leg.stepsCount) { index in
            try leg.steps(at: index).map {
                try RouteStep(
                    nro: $0,
                    buffer: buffer,
                    legIndex: legIndex,
                    index: Int(index),
                    administrativeRegions: administrativeRegions,
                    context: context
                )
            }
        }
    }

    static func nroIncidents(_ leg: NRORouteLeg, context: NROBuildContext) throws -> [Incident]? {
        guard leg.hasIncidents else { return nil }
        return try context.array(count: leg.incidentsCount) { index in
            try leg.incidents(at: index).map { try Incident(nro: $0, context: context) }
        }
    }

    static func nroNotifications(
        _ leg: NRORouteLeg,
        context: NROBuildContext
    ) throws -> [RouteNotification]? {
        guard leg.hasNotifications else { return nil }
        return try context.array(count: leg.notificationsCount) { index in
            try leg.notifications(at: index).map { try RouteNotification(nro: $0, context: context) }
        }
    }

    static func nroClosures(_ leg: NRORouteLeg, context: NROBuildContext) throws -> [Closure]? {
        guard leg.hasClosures else { return nil }
        return try context.array(count: leg.closuresCount) { index in
            try leg.closures(at: index).map { try Closure(nro: $0, context: context) }
        }
    }

    static func nroViaWaypoints(
        _ leg: NRORouteLeg,
        context: NROBuildContext
    ) -> [SilentWaypoint]? {
        guard leg.hasViaWaypoints else { return nil }
        return context.array(count: leg.viaWaypointsCount) { index in
            leg.viaWaypoints(at: index).map { SilentWaypoint(nro: $0, context: context) }
        }
    }

    static func nroForeignMembers(_ leg: NRORouteLeg, context: NROBuildContext) -> JSONObject {
        context.foreignMembers(
            leg.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }

    // MARK: Annotation

    static func nroSegmentDistances(_ annotation: NROLegAnnotation?) -> [Turf.LocationDistance]? {
        guard let annotation, annotation.hasDistance else { return nil }
        return annotation.distance
    }

    static func nroExpectedSegmentTravelTimes(_ annotation: NROLegAnnotation?) -> [TimeInterval]? {
        guard let annotation, annotation.hasDuration else { return nil }
        return annotation.duration
    }

    static func nroSegmentSpeeds(_ annotation: NROLegAnnotation?) -> [LocationSpeed]? {
        guard let annotation, annotation.hasSpeed else { return nil }
        return annotation.speed
    }

    static func nroSegmentCongestionLevels(
        _ annotation: NROLegAnnotation?
    ) throws -> [CongestionLevel]? {
        guard let annotation, annotation.hasCongestion else { return nil }
        // An unrecognized level fails `CongestionLevel`'s decoding on the JSON path, too.
        return try (0..<annotation.congestionCount).map { index -> CongestionLevel in
            guard let wrapper = annotation.congestion(at: index),
                  let level = NROEnums.congestionLevel(wrapper.value, raw: { wrapper.unrecognizedValue })
            else { throw NROBuildError.invalidValue(field: Attributes.CodingKeys.segmentCongestionLevels, value: nil) }
            return level
        }
    }

    static func nroSegmentNumericCongestionLevels(
        _ annotation: NROLegAnnotation?
    ) -> [NumericCongestionLevel?]? {
        guard let annotation, annotation.hasCongestionNumeric else { return nil }
        // -1 stands for a JSON `null`.
        return annotation.congestionNumeric.map { $0 < 0 ? nil : Int($0) }
    }

    static func nroSegmentMaximumSpeedLimits(
        _ annotation: NROLegAnnotation?,
        context: NROBuildContext
    ) throws -> [Measurement<UnitSpeed>?]? {
        guard let annotation, annotation.hasMaxspeed else { return nil }
        return try (0..<annotation.maxspeedCount).map { index -> Measurement<UnitSpeed>? in
            guard let maxSpeed = annotation.maxspeed(at: index) else {
                throw NROBuildError.invalidValue(field: Attributes.CodingKeys.segmentMaximumSpeedLimits, value: nil)
            }
            return try speedLimit(maxSpeed, context: context)
        }
    }

    static func nroTrafficTendencies(_ annotation: NROLegAnnotation?) throws -> [TrafficTendency]? {
        guard let annotation, annotation.hasTrafficTendency else { return nil }
        return try annotation.trafficTendency.map { value -> TrafficTendency in
            guard let tendency = TrafficTendency(rawValue: Int(value)) else {
                throw NROBuildError.invalidValue(field: Attributes.CodingKeys.trafficTendencies, value: String(value))
            }
            return tendency
        }
    }

    static func nroAttributesForeignMembers(
        _ annotation: NROLegAnnotation?,
        context: NROBuildContext
    ) -> JSONObject {
        guard let annotation else { return [:] }
        return context.foreignMembers(
            annotation.unrecognizedProperties,
            excluding: Attributes.CodingKeys.self,
            adding: unmodeledMembers(of: annotation)
        )
    }

    /// Mirrors `SpeedLimitDescriptor.init(from:)` followed by `Measurement.init(speedLimitDescriptor:)`.
    private static func speedLimit(
        _ maxSpeed: NROMaxSpeed,
        context: NROBuildContext
    ) throws -> Measurement<UnitSpeed>? {
        if maxSpeed.none_ ?? false {
            return Measurement(value: .infinity, unit: .kilometersPerHour)
        }
        if maxSpeed.unknown ?? false {
            return nil
        }
        typealias Keys = SpeedLimitDescriptor.CodingKeys
        let bytes = maxSpeed.unrecognizedProperties
        guard let nroUnit = maxSpeed.unit,
              let unit = NROEnums.speedUnit(
                  nroUnit,
                  raw: { FlexBuffers.string(forKey: Keys.unit.stringValue, in: bytes) }
              )
        else { throw NROBuildError.missingField(Keys.unit) }
        return try Measurement(value: Double(context.require(maxSpeed.speed, Keys.speed)), unit: unit)
    }

    /// `freeflow_speed` and `current_speed` are schema fields without a Swift counterpart.
    private static func unmodeledMembers(of annotation: NROLegAnnotation) -> JSONObject {
        func nullable(_ values: [Int32]) -> JSONValue {
            .array(values.map { (value: Int32) -> JSONValue? in value < 0 ? nil : .number(Double(value)) })
        }
        var members = JSONObject()
        if annotation.hasFreeflowSpeed {
            members[NROKey.freeflowSpeed.stringValue] = nullable(annotation.freeflowSpeed)
        }
        if annotation.hasCurrentSpeed {
            members[NROKey.currentSpeed.stringValue] = nullable(annotation.currentSpeed)
        }
        return members
    }
}

extension RouteLeg.Closure {
    init(nro closure: NROClosure, context: NROBuildContext) throws {
        let start = Int(closure.geometryIndexStart)
        let end = Int(closure.geometryIndexEnd)
        guard start >= 0, start <= end else {
            throw NROBuildError.invalidValue(field: CodingKeys.geometryIndexEnd, value: "\(start)..<\(end)")
        }
        self.shapeIndexRange = start..<end
        self.foreignMembers = context.foreignMembers(
            closure.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }
}

extension NROEnums {
    /// The schema's `UnknownCongestion` is the documented value "unknown"; its `Unknown` is an unrecognized string.
    static func congestionLevel(
        _ value: NROCongestionLevel,
        raw: () -> String?
    ) -> CongestionLevel? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .unknowncongestion: return .unknown
            case .low: return .low
            case .moderate: return .moderate
            case .heavy: return .heavy
            case .severe: return .severe
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { CongestionLevel(rawValue: $0) }
        }
    }
}
#endif
