import Foundation
import Turf

/// A ``RouteLeg`` object defines a single leg of a route between two waypoints. If the overall route has only two
/// waypoints, it has a single ``RouteLeg`` object that covers the entire route. The route leg object includes
/// information about the leg, such as its name, distance, and expected travel time. Depending on the criteria used to
/// calculate the route, the route leg object may also include detailed turn-by-turn instructions.
///
/// You do not create instances of this class directly. Instead, you receive route leg objects as part of route objects
/// when you request directions using the `Directions.calculate(_:completionHandler:)` method.
public struct RouteLeg: Codable, ForeignMemberContainer, Equatable, Sendable {
    public var foreignMembers: JSONObject {
        get { deferred.read(plain: { $0.foreignMembers }, native: { $0.foreignMembers }) }
        set { mutateDeferredFields { $0.foreignMembers = newValue } }
    }

    /// Foreign attribute arrays associated with this leg.
    ///
    /// This library does not officially support any attribute that is documented as a “beta” annotation type in the
    /// Mapbox Directions API response format, but you can get and set it as an element of this `JSONObject`. It is
    /// round-tripped to the `annotation` property in JSON.
    ///
    /// For non-attribute-related foreign members, use the ``foreignMembers`` property.
    public var attributesForeignMembers: JSONObject {
        get { deferred.read(plain: { $0.attributesForeignMembers }, native: { $0.attributesForeignMembers }) }
        set { mutateDeferredFields { $0.attributesForeignMembers = newValue } }
    }

    public enum CodingKeys: String, CodingKey, CaseIterable {
        case source
        case destination
        case steps
        case name = "summary"
        case distance
        case expectedTravelTime = "duration"
        case typicalTravelTime = "duration_typical"
        case profileIdentifier
        case annotation
        case administrativeRegions = "admins"
        case incidents
        case notifications
        case viaWaypoints = "via_waypoints"
        case closures
        case roadCameras = "road_cameras"
    }

    // MARK: Creating a Leg

    /// Initializes a route leg.
    /// - Parameters:
    ///   - steps: The steps that are traversed in order.
    ///   - name: A name that describes the route leg.
    ///   - distance: The route leg’s expected travel time, measured in seconds.
    ///   - expectedTravelTime: The route leg’s expected travel time, measured in seconds.
    ///   - typicalTravelTime: The route leg’s typical travel time, measured in seconds.
    ///   - profileIdentifier: The primary mode of transportation for the route leg.
    public init(
        steps: [RouteStep],
        name: String,
        distance: Turf.LocationDistance,
        expectedTravelTime: TimeInterval,
        typicalTravelTime: TimeInterval? = nil,
        profileIdentifier: ProfileIdentifier
    ) {
        self.init(
            deferred: .plain(DeferredFields(steps: steps)),
            name: name,
            distance: distance,
            expectedTravelTime: expectedTravelTime,
            typicalTravelTime: typicalTravelTime,
            profileIdentifier: profileIdentifier
        )
    }

    init(
        deferred: Deferred,
        name: String,
        distance: Turf.LocationDistance,
        expectedTravelTime: TimeInterval,
        typicalTravelTime: TimeInterval?,
        profileIdentifier: ProfileIdentifier
    ) {
        self.deferred = deferred
        self.name = name
        self.distance = distance
        self.expectedTravelTime = expectedTravelTime
        self.typicalTravelTime = typicalTravelTime
        self.profileIdentifier = profileIdentifier
    }

    /// Creates a route leg from a decoder.
    /// - Precondition: If the decoder is decoding JSON data from an API response, the `Decoder.userInfo` dictionary
    /// must contain a ``RouteOptions`` or ``MatchOptions`` object in the ``Swift/CodingUserInfoKey/options`` key. If it
    /// does not, a ``DirectionsCodingError/missingOptions`` error is thrown.
    /// - parameter decoder: The decoder of JSON-formatted API response data or a previously encoded ``RouteLeg``
    /// object.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.source = try container.decodeIfPresent(Waypoint.self, forKey: .source)
        self.destination = try container.decodeIfPresent(Waypoint.self, forKey: .destination)
        self.name = try container.decode(String.self, forKey: .name)
        self.distance = try container.decode(Turf.LocationDistance.self, forKey: .distance)
        self.expectedTravelTime = try container.decode(TimeInterval.self, forKey: .expectedTravelTime)
        self.typicalTravelTime = try container.decodeIfPresent(TimeInterval.self, forKey: .typicalTravelTime)

        if let profileIdentifier = try container.decodeIfPresent(ProfileIdentifier.self, forKey: .profileIdentifier) {
            self.profileIdentifier = profileIdentifier
        } else if let options = decoder.userInfo[.options] as? DirectionsOptions {
            self.profileIdentifier = options.profileIdentifier
        } else {
            throw DirectionsCodingError.missingOptions
        }

        var fields = DeferredFields()
        if let admins = try container.decodeIfPresent([AdministrativeRegion].self, forKey: .administrativeRegions) {
            fields.administrativeRegions = admins
            fields.steps = try RouteStep.decode(
                from: container.superDecoder(forKey: .steps),
                administrativeRegions: admins
            )
        } else {
            fields.steps = try container.decode([RouteStep].self, forKey: .steps)
        }

        if let attributes = try container.decodeIfPresent(Attributes.self, forKey: .annotation) {
            fields.segmentDistances = attributes.segmentDistances
            fields.expectedSegmentTravelTimes = attributes.expectedSegmentTravelTimes
            fields.segmentSpeeds = attributes.segmentSpeeds
            fields.segmentCongestionLevels = attributes.segmentCongestionLevels
            fields.segmentNumericCongestionLevels = attributes.segmentNumericCongestionLevels
            fields.segmentMaximumSpeedLimits = attributes.segmentMaximumSpeedLimits
            fields.trafficTendencies = attributes.trafficTendencies
            fields.attributesForeignMembers = attributes.foreignMembers
        }

        fields.incidents = try container.decodeIfPresent([Incident].self, forKey: .incidents)
        fields.notifications = try container.decodeIfPresent([RouteNotification].self, forKey: .notifications)
        fields.closures = try container.decodeIfPresent([Closure].self, forKey: .closures)
        fields.viaWaypoints = try container.decodeIfPresent([SilentWaypoint].self, forKey: .viaWaypoints)
        self.deferred = .plain(fields)

        if let roadCameras = try container.decodeIfPresent([RoadCamera].self, forKey: .roadCameras) {
            self.roadCameras = roadCameras
        }

        try decodeForeignMembers(notKeyedBy: CodingKeys.self, with: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        try container.encode(destination, forKey: .destination)
        try container.encode(steps, forKey: .steps)
        try container.encode(name, forKey: .name)
        try container.encode(distance, forKey: .distance)
        try container.encode(expectedTravelTime, forKey: .expectedTravelTime)
        try container.encodeIfPresent(typicalTravelTime, forKey: .typicalTravelTime)
        try container.encode(profileIdentifier, forKey: .profileIdentifier)

        var attributes = attributes
        if !attributes.isEmpty {
            attributes.foreignMembers = attributesForeignMembers
            try container.encode(attributes, forKey: .annotation)
        }

        if let admins = administrativeRegions {
            try container.encode(admins, forKey: .administrativeRegions)
        }

        if let incidents {
            try container.encode(incidents, forKey: .incidents)
        }
        if let notifications {
            try container.encode(notifications, forKey: .notifications)
        }
        if let closures {
            try container.encode(closures, forKey: .closures)
        }

        if let viaWaypoints {
            try container.encode(viaWaypoints, forKey: .viaWaypoints)
        }

        if let roadCameras {
            try container.encode(roadCameras, forKey: .roadCameras)
        }

        try encodeForeignMembers(notKeyedBy: CodingKeys.self, to: encoder)
    }

    // MARK: Getting the Endpoints of the Leg

    /// The starting point of the route leg.
    ///
    /// Unless this is the first leg of the route, the source of this leg is the same as the destination of the previous
    /// leg.
    ///
    /// This property is set to `nil` if the leg was decoded from a JSON RouteLeg object.
    public var source: Waypoint?

    /// The endpoint of the route leg.
    ///
    /// Unless this is the last leg of the route, the destination of this leg is the same as the source of the next leg.
    ///
    /// This property is set to `nil` if the leg was decoded from a JSON RouteLeg object.
    public var destination: Waypoint?

    // MARK: Getting the Steps Along the Leg

    /// An array of one or more ``RouteStep`` objects representing the steps for traversing this leg of the route.
    ///
    /// Each route step object corresponds to a distinct maneuver and the approach to the next maneuver.
    ///
    /// This array is empty if the original ``RouteOptions`` object’s ``DirectionsOptions/includesSteps`` property is
    /// set to
    /// `false`.
    public var steps: [RouteStep] {
        deferred.read(plain: { $0.steps }, native: { $0.steps })
    }

    /// The ranges of each step’s segments within the overall leg.
    ///
    /// Each range corresponds to an element of the ``steps`` property. Use this property to safely subscript
    /// segment-based properties such as ``segmentCongestionLevels`` and ``segmentMaximumSpeedLimits``.
    ///
    /// This array is empty if the original ``RouteOptions`` object’s ``DirectionsOptions/includesSteps`` property is
    /// set to
    /// `false`.
    public var segmentRangesByStep: [Range<Int>] {
        segmentRangesCache.value { Self.segmentRanges(of: steps) }
    }

    private static func segmentRanges(of steps: [RouteStep]) -> [Range<Int>] {
        var segmentRangesByStep: [Range<Int>] = []
        var currentStepStartIndex = 0
        for step in steps {
            if let coordinateCount = step.shapeCoordinateCount {
                let stepCoordinateCount = step.maneuverType == .arrive ? 0 : max(coordinateCount - 1, 0)
                let currentStepEndIndex = currentStepStartIndex.advanced(by: stepCoordinateCount)
                segmentRangesByStep.append(currentStepStartIndex..<currentStepEndIndex)
                currentStepStartIndex = currentStepEndIndex
            } else {
                segmentRangesByStep.append(currentStepStartIndex..<currentStepStartIndex)
            }
        }
        return segmentRangesByStep
    }

    // MARK: Getting Per-Segment Attributes Along the Leg

    /// An array containing the distance (measured in meters) between each coordinate in the route leg geometry.
    ///
    /// This property is set if the ``DirectionsOptions/attributeOptions`` property contains
    /// ``AttributeOptions/distance``.
    public var segmentDistances: [Turf.LocationDistance]? {
        get { deferred.read(plain: { $0.segmentDistances }, native: { $0.segmentDistances }) }
        set { mutateDeferredFields { $0.segmentDistances = newValue } }
    }

    /// An array containing the expected travel time (measured in seconds) between each coordinate in the route leg
    /// geometry.
    ///
    /// These values are dynamic, accounting for any conditions that may change along a segment, such as traffic
    /// congestion if the profile identifier is set to ``ProfileIdentifier/automobileAvoidingTraffic``.
    ///
    /// This property is set if the ``DirectionsOptions/attributeOptions`` property contains
    /// ``AttributeOptions/expectedTravelTime``.
    public var expectedSegmentTravelTimes: [TimeInterval]? {
        get { deferred.read(plain: { $0.expectedSegmentTravelTimes }, native: { $0.expectedSegmentTravelTimes }) }
        set { mutateDeferredFields { $0.expectedSegmentTravelTimes = newValue } }
    }

    /// An array containing the expected average speed (measured in meters per second) between each coordinate in the
    /// route leg geometry.
    ///
    /// These values are dynamic; rather than speed limits, they account for the road’s classification and/or any
    /// traffic congestion (if the profile identifier is set to ``ProfileIdentifier/automobileAvoidingTraffic``).
    ///
    /// This property is set if the ``DirectionsOptions/attributeOptions`` property contains ``AttributeOptions/speed``.
    public var segmentSpeeds: [LocationSpeed]? {
        get { deferred.read(plain: { $0.segmentSpeeds }, native: { $0.segmentSpeeds }) }
        set { mutateDeferredFields { $0.segmentSpeeds = newValue } }
    }

    /// An array containing the traffic congestion level along each road segment in the route leg geometry.
    ///
    /// Traffic data is available in [a number of countries and territories
    /// worldwide](https://docs.mapbox.com/help/how-mapbox-works/directions/#traffic-data).
    /// You can color-code a route line according to the congestion level along each segment of the route.
    ///
    /// This property is set if the ``DirectionsOptions/attributeOptions`` property contains
    /// ``AttributeOptions/congestionLevel``.
    public var segmentCongestionLevels: [CongestionLevel]? {
        get { deferred.read(plain: { $0.segmentCongestionLevels }, native: { $0.segmentCongestionLevels }) }
        set { mutateDeferredFields { $0.segmentCongestionLevels = newValue } }
    }

    /// An array containing the traffic congestion level along each road segment in the route leg geometry in numeric
    /// form.
    ///
    /// Entries may be `nil` if congestion on that segment is not known.
    ///
    ///  Traffic data is available in [a number of countries and territories
    /// worldwide](https://docs.mapbox.com/help/how-mapbox-works/directions/#traffic-data).
    ///
    ///  You can color-code a route line according to the congestion level along each segment of the route.
    ///
    ///  This property is set if the ``DirectionsOptions/attributeOptions`` property contains
    /// ``AttributeOptions/numericCongestionLevel``.
    public var segmentNumericCongestionLevels: [NumericCongestionLevel?]? {
        get { deferred.read(plain: { $0.segmentNumericCongestionLevels }, native: { $0.segmentNumericCongestionLevels })
        }
        set { mutateDeferredFields { $0.segmentNumericCongestionLevels = newValue } }
    }

    /// An array containing the maximum speed limit along each road segment along the route leg’s shape.
    ///
    /// The maximum speed may be an advisory speed limit for segments where legal limits are not posted, such as highway
    /// entrance and exit ramps. If the speed limit along a particular segment is unknown, it is represented in the
    /// array by a measurement whose value is negative. If the speed is unregulated along the segment, such as on the
    /// German _Autobahn_ system, it is represented by a measurement whose value is `Double.infinity`.
    ///
    /// Speed limit data is available in [a number of countries and territories
    /// worldwide](https://docs.mapbox.com/help/how-mapbox-works/directions/).
    ///
    /// This property is set if the ``DirectionsOptions/attributeOptions`` property contains
    /// ``AttributeOptions/maximumSpeedLimit``.
    public var segmentMaximumSpeedLimits: [Measurement<UnitSpeed>?]? {
        get { deferred.read(plain: { $0.segmentMaximumSpeedLimits }, native: { $0.segmentMaximumSpeedLimits }) }
        set { mutateDeferredFields { $0.segmentMaximumSpeedLimits = newValue } }
    }

    /// An array of ``RouteLeg/Closure`` objects describing live-traffic related closures that occur along the route.
    ///
    /// This information is only available for the `mapbox/driving-traffic` profile and when
    /// ``DirectionsOptions/attributeOptions`` property contains ``AttributeOptions/closures``.
    public var closures: [Closure]? {
        get { deferred.read(plain: { $0.closures }, native: { $0.closures }) }
        set { mutateDeferredFields { $0.closures = newValue } }
    }

    /// The tendency value conveys the changing state of traffic congestion (increasing, decreasing, constant etc).
    public var trafficTendencies: [TrafficTendency]? {
        get { deferred.read(plain: { $0.trafficTendencies }, native: { $0.trafficTendencies }) }
        set { mutateDeferredFields { $0.trafficTendencies = newValue } }
    }

    /// The full collection of attributes along the leg.
    var attributes: Attributes {
        get {
            return Attributes(
                segmentDistances: segmentDistances,
                expectedSegmentTravelTimes: expectedSegmentTravelTimes,
                segmentSpeeds: segmentSpeeds,
                segmentCongestionLevels: segmentCongestionLevels,
                segmentNumericCongestionLevels: segmentNumericCongestionLevels,
                segmentMaximumSpeedLimits: segmentMaximumSpeedLimits,
                trafficTendencies: trafficTendencies
            )
        }
        set {
            mutateDeferredFields { fields in
                fields.segmentDistances = newValue.segmentDistances
                fields.expectedSegmentTravelTimes = newValue.expectedSegmentTravelTimes
                fields.segmentSpeeds = newValue.segmentSpeeds
                fields.segmentCongestionLevels = newValue.segmentCongestionLevels
                fields.segmentNumericCongestionLevels = newValue.segmentNumericCongestionLevels
                fields.segmentMaximumSpeedLimits = newValue.segmentMaximumSpeedLimits
                fields.trafficTendencies = newValue.trafficTendencies
            }
        }
    }

    /// Returns the ISO 3166-1 alpha-2 region code for the administrative region through which the given intersection
    /// passes. The intersection is identified by its step index and intersection index.
    ///
    /// - SeeAlso: ``Intersection/regionCode``
    public func regionCode(atStepIndex stepIndex: Int, intersectionIndex: Int) -> String? {
        guard let administrativeRegions,
              steps.indices.contains(stepIndex),
              let adminIndices = steps[stepIndex].administrativeAreaContainerByIntersection,
              adminIndices.indices.contains(intersectionIndex),
              let adminIndex = adminIndices[intersectionIndex],
              administrativeRegions.indices.contains(adminIndex)
        else {
            return nil
        }
        return administrativeRegions[adminIndex].countryCode
    }

    // MARK: Getting Statistics About the Leg

    /// A name that describes the route leg.
    ///
    /// The name describes the leg using the most significant roads or trails along the route leg. You can display this
    /// string to the user to help the user can distinguish one route from another based on how the legs of the routes
    /// are named.
    ///
    /// The leg’s name does not identify the start and end points of the leg. To distinguish one leg from another within
    /// the same route, concatenate the ``name`` properties of the ``source`` and ``destination`` waypoints.
    public let name: String

    /// The route leg’s distance, measured in meters.
    ///
    /// The value of this property accounts for the distance that the user must travel to arrive at the destination from
    /// the source. It is not the direct distance between the source and destination, nor should not assume that the
    /// user would travel along this distance at a fixed speed.
    public let distance: Turf.LocationDistance

    /// The route leg’s expected travel time, measured in seconds.
    ///
    /// The value of this property reflects the time it takes to traverse the route leg. If the route was calculated
    /// using the ``ProfileIdentifier/automobileAvoidingTraffic`` profile, this property reflects current traffic
    /// conditions at the time of the request, not necessarily the traffic conditions at the time the user would begin
    /// this leg. For other profiles, this property reflects travel time under ideal conditions and does not account for
    /// traffic congestion. If the leg makes use of a ferry or train, the actual travel time may additionally be subject
    /// to the schedules of those services.
    ///
    /// Do not assume that the user would travel along the leg at a fixed speed. For the expected travel time on each
    /// individual segment along the leg, use the ``RouteStep/expectedTravelTime`` property. For more granularity,
    /// specify the ``AttributeOptions/expectedTravelTime`` option and use the ``expectedSegmentTravelTimes`` property.
    public var expectedTravelTime: TimeInterval

    /// The administrative regions through which the leg passes.
    ///
    /// Items are ordered by appearance, most recent one is at the beginning. This property is set to `nil` if no
    /// administrative region data is available.
    /// You can alse refer to ``Intersection/regionCode`` to get corresponding region string code.
    public var administrativeRegions: [AdministrativeRegion]? {
        get { deferred.read(plain: { $0.administrativeRegions }, native: { $0.administrativeRegions }) }
        set { mutateDeferredFields { $0.administrativeRegions = newValue } }
    }

    /// Contains ``Incident``s data which occur during current ``RouteLeg``.
    ///
    /// Items are ordered by appearance, most recent one is at the beginning.
    /// This property is set to `nil` if incidents data is not available.
    public var incidents: [Incident]? {
        get { deferred.read(plain: { $0.incidents }, native: { $0.incidents }) }
        set { mutateDeferredFields { $0.incidents = newValue } }
    }

    /// An array of ``RouteNotification`` objects describing warnings or constraint violations along the route.
    ///
    /// Notifications are available on `driving` and `driving-traffic` profiles when
    /// the `notifications` parameter is included in the request. This property is `nil` if no
    /// notification data is available.
    public var notifications: [RouteNotification]? {
        get { deferred.read(plain: { $0.notifications }, native: { $0.notifications }) }
        set { mutateDeferredFields { $0.notifications = newValue } }
    }

    /// Describes where a particular ``Waypoint`` passed to ``RouteOptions`` matches to the route along a ``RouteLeg``.
    ///
    /// The property is non-nil when for one or several ``Waypoint`` objects passed to ``RouteOptions`` have
    /// ``Waypoint/separatesLegs`` property set to `false`.
    public var viaWaypoints: [SilentWaypoint]? {
        get { deferred.read(plain: { $0.viaWaypoints }, native: { $0.viaWaypoints }) }
        set { mutateDeferredFields { $0.viaWaypoints = newValue } }
    }

    /// The route leg’s typical travel time, measured in seconds.
    ///
    /// The value of this property reflects the typical time it takes to traverse the route leg. This property is
    /// available when using the ``ProfileIdentifier/automobileAvoidingTraffic`` profile. This property reflects typical
    /// traffic conditions at the time of the request, not necessarily the typical traffic conditions at the time the
    /// user would begin this leg. If the leg makes use of a ferry, the typical travel time may additionally be subject
    /// to the schedule of this service.
    ///
    /// Do not assume that the user would travel along the route at a fixed speed. For more granular typical travel
    /// times, use the ``RouteStep/typicalTravelTime`` property.
    public var typicalTravelTime: TimeInterval?

    // MARK: Reproducing the Route

    /// The primary mode of transportation for the route leg.
    ///
    /// The value of this property depends on the ``DirectionsOptions/profileIdentifier`` property of the original
    /// ``RouteOptions`` object. This property reflects the primary mode of transportation used for the route leg.
    /// Individual steps along the route leg might use different modes of transportation as necessary.
    public let profileIdentifier: ProfileIdentifier

    var deferred: Deferred
    private let segmentRangesCache = SegmentRangesCache()

    /// The road cameras collection along the route leg.
    @_spi(ExperimentalMapboxAPI)
    public var roadCameras: [RoadCamera]?
}

extension RouteLeg: CustomStringConvertible {
    public var description: String {
        return name
    }
}

extension RouteLeg: CustomQuickLookConvertible {
    func debugQuickLookObject() -> Any? {
        let coordinates = steps.reduce([]) { $0 + ($1.shape?.coordinates ?? []) }
        guard !coordinates.isEmpty else {
            return nil
        }
        return debugQuickLookURL(illustrating: LineString(coordinates))
    }
}

extension RouteLeg {
    /// Live-traffic related closure that occured along the route.
    public struct Closure: Codable, Equatable, ForeignMemberContainer, Sendable {
        public var foreignMembers: JSONObject = [:]

        enum CodingKeys: String, CodingKey, CaseIterable {
            case geometryIndexStart = "geometry_index_start"
            case geometryIndexEnd = "geometry_index_end"
        }

        /// The range of segments within the current leg, where the closure spans.
        public var shapeIndexRange: Range<Int>

        init(shapeIndexRange: Range<Int>) {
            self.shapeIndexRange = shapeIndexRange
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)

            let geometryIndexStart = try container.decode(Int.self, forKey: .geometryIndexStart)
            let geometryIndexEnd = try container.decode(Int.self, forKey: .geometryIndexEnd)
            guard geometryIndexStart >= 0, geometryIndexStart <= geometryIndexEnd else {
                throw DecodingError.dataCorruptedError(
                    forKey: .geometryIndexEnd,
                    in: container,
                    debugDescription: """
                    geometry_index_start (\(geometryIndexStart)) must be non-negative \
                    and less than or equal to geometry_index_end (\(geometryIndexEnd)).
                    """
                )
            }
            self.shapeIndexRange = geometryIndexStart..<geometryIndexEnd

            try decodeForeignMembers(notKeyedBy: CodingKeys.self, with: decoder)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)

            try container.encode(shapeIndexRange.lowerBound, forKey: .geometryIndexStart)
            try container.encode(shapeIndexRange.upperBound, forKey: .geometryIndexEnd)

            try encodeForeignMembers(notKeyedBy: CodingKeys.self, to: encoder)
        }
    }
}

extension [RouteLeg] {
    /// Populates source and destination information for each leg with waypoint information, typically gathered from
    /// ``DirectionsOptions``.
    public mutating func populate(waypoints: [Waypoint]) {
        guard !isEmpty else { return }

        let endpoints = zip(waypoints.prefix(upTo: waypoints.endIndex - 1), waypoints.suffix(from: 1))

        var legIndex: Index = startIndex
        for endpoint in endpoints where legIndex != endIndex {
            self[legIndex].source = endpoint.0
            self[legIndex].destination = endpoint.1

            legIndex = self.index(after: legIndex)
        }
    }
}

extension RouteLeg {
    public static func == (lhs: RouteLeg, rhs: RouteLeg) -> Bool {
        return lhs.source == rhs.source &&
            lhs.destination == rhs.destination &&
            lhs.name == rhs.name &&
            lhs.distance == rhs.distance &&
            lhs.expectedTravelTime == rhs.expectedTravelTime &&
            lhs.typicalTravelTime == rhs.typicalTravelTime &&
            lhs.profileIdentifier == rhs.profileIdentifier &&
            lhs.roadCameras == rhs.roadCameras &&
            lhs.deferredFieldsEqual(rhs)
    }

    /// Short-circuits when both are `.native` and `isKnownEqual(to:)` holds: same table in the same buffer, or
    /// equal non-zero `hash` (0 means absent, so it never proves equality).
    private func deferredFieldsEqual(_ other: RouteLeg) -> Bool {
        if case .native(let lhs) = deferred, case .native(let rhs) = other.deferred, lhs.isKnownEqual(to: rhs) {
            return true
        }
        return steps == other.steps &&
            segmentDistances == other.segmentDistances &&
            expectedSegmentTravelTimes == other.expectedSegmentTravelTimes &&
            segmentSpeeds == other.segmentSpeeds &&
            segmentCongestionLevels == other.segmentCongestionLevels &&
            segmentNumericCongestionLevels == other.segmentNumericCongestionLevels &&
            segmentMaximumSpeedLimits == other.segmentMaximumSpeedLimits &&
            trafficTendencies == other.trafficTendencies &&
            administrativeRegions == other.administrativeRegions &&
            incidents == other.incidents &&
            notifications == other.notifications &&
            viaWaypoints == other.viaWaypoints
    }
}

// MARK: - Deferred fields

extension RouteLeg {
    /// Deferred fields of a leg; a `.native` leg reads them from the buffer on first access.
    /// Writes to stored properties, such as from `populate(waypoints:)` and `legSeparators`, keep the leg `.native`.
    struct DeferredFields {
        var steps: [RouteStep] = []
        var segmentDistances: [Turf.LocationDistance]?
        var expectedSegmentTravelTimes: [TimeInterval]?
        var segmentSpeeds: [LocationSpeed]?
        var segmentCongestionLevels: [CongestionLevel]?
        var segmentNumericCongestionLevels: [NumericCongestionLevel?]?
        var segmentMaximumSpeedLimits: [Measurement<UnitSpeed>?]?
        var closures: [Closure]?
        var trafficTendencies: [TrafficTendency]?
        var administrativeRegions: [AdministrativeRegion]?
        var incidents: [Incident]?
        var notifications: [RouteNotification]?
        var viaWaypoints: [SilentWaypoint]?
        var foreignMembers: JSONObject = [:]
        var attributesForeignMembers: JSONObject = [:]
    }

    enum Deferred {
        case plain(DeferredFields)
        case native(any RouteLegNativeDeferredFields)

        func read<T>(plain: (DeferredFields) -> T, native: (any RouteLegNativeDeferredFields) -> T) -> T {
            switch self {
            case .plain(let plainFields): return plain(plainFields)
            case .native(let nativeFields): return native(nativeFields)
            }
        }
    }

    @_spi(MapboxInternal)
    public var isNativeBacked: Bool {
        if case .native = deferred { return true }
        return false
    }

    /// The first write to a field in ``DeferredFields`` turns a `.native` leg into `.plain`.
    mutating func mutateDeferredFields(_ body: (inout DeferredFields) -> Void) {
        var fields: DeferredFields = switch deferred {
        case .plain(let plainFields): plainFields
        case .native(let nativeFields): nativeFields.materialize()
        }
        // Drops `deferred`'s reference so that `body` mutates the arrays in place.
        deferred = .plain(DeferredFields())
        body(&fields)
        deferred = .plain(fields)
    }
}

/// Deferred fields of a leg backed by a native route object. Implemented next to the buffer readers so that
/// the models do not depend on them.
protocol RouteLegNativeDeferredFields: AnyObject, Sendable {
    var steps: [RouteStep] { get }
    var segmentDistances: [Turf.LocationDistance]? { get }
    var expectedSegmentTravelTimes: [TimeInterval]? { get }
    var segmentSpeeds: [LocationSpeed]? { get }
    var segmentCongestionLevels: [CongestionLevel]? { get }
    var segmentNumericCongestionLevels: [NumericCongestionLevel?]? { get }
    var segmentMaximumSpeedLimits: [Measurement<UnitSpeed>?]? { get }
    var closures: [RouteLeg.Closure]? { get }
    var trafficTendencies: [TrafficTendency]? { get }
    var administrativeRegions: [AdministrativeRegion]? { get }
    var incidents: [Incident]? { get }
    var notifications: [RouteNotification]? { get }
    var viaWaypoints: [SilentWaypoint]? { get }
    var foreignMembers: JSONObject { get }
    var attributesForeignMembers: JSONObject { get }

    /// Builds every deferred field, reusing the ones that are already cached.
    func materialize() -> RouteLeg.DeferredFields

    /// `true` only when equality is proven without reading fields; `false` means "unknown".
    func isKnownEqual(to other: any RouteLegNativeDeferredFields) -> Bool
}

/// Caches the ranges derived from `steps`. Shared by copies of a leg, which is safe because `steps` has no setter.
final class SegmentRangesCache: @unchecked Sendable {
    private let lock = NSLock()
    private var ranges: [Range<Int>]?

    func value(_ build: () -> [Range<Int>]) -> [Range<Int>] {
        lock.lock()
        defer { lock.unlock() }
        if let ranges { return ranges }
        let built = build()
        ranges = built
        return built
    }
}
