import Foundation
import Turf

/// A ``Route`` object defines a single route that the user can follow to visit a series of waypoints in order. The
/// route object includes information about the route, such as its distance and expected travel time. Depending on the
/// criteria used to calculate the route, the route object may also include detailed turn-by-turn instructions.
///
/// Typically, you do not create instances of this class directly. Instead, you receive route objects when you request
/// directions using the `Directions.calculate(_:completionHandler:)` or
/// `Directions.calculateRoutes(matching:completionHandler:)` method. However, if you use the
/// `Directions.url(forCalculating:)` method instead, you can use `JSONDecoder` to convert the HTTP response into a
/// ``RouteResponse`` or ``MapMatchingResponse`` object and access the ``RouteResponse/routes`` or
/// ``MapMatchingResponse/matches`` property.
public struct Route: DirectionsResult {
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case tollPrices = "toll_costs"
    }

    public var shape: Turf.LineString? {
        get { deferred.read(plain: { $0.shape }, native: { $0.shape }) }
        set { mutateDeferredFields { $0.shape = newValue } }
    }

    public var legs: [RouteLeg]

    public var distance: Turf.LocationDistance

    public var expectedTravelTime: TimeInterval

    public var typicalTravelTime: TimeInterval?

    public var speechLocale: Locale?

    public var fetchStartDate: Date?

    public var responseEndDate: Date?

    public var responseContainsSpeechLocale: Bool

    public var foreignMembers: Turf.JSONObject {
        get { deferred.read(plain: { $0.foreignMembers }, native: { $0.foreignMembers }) }
        set { mutateDeferredFields { $0.foreignMembers = newValue } }
    }

    var deferred: Deferred

    /// Initializes a route.
    /// - Parameters:
    ///   - legs: The legs that are traversed in order.
    ///   - shape: The roads or paths taken as a contiguous polyline.
    ///   - distance: The route’s distance, measured in meters.
    ///   - expectedTravelTime: The route’s expected travel time, measured in seconds.
    ///   - typicalTravelTime: The route’s typical travel time, measured in seconds.
    public init(
        legs: [RouteLeg],
        shape: LineString?,
        distance: LocationDistance,
        expectedTravelTime: TimeInterval,
        typicalTravelTime: TimeInterval? = nil
    ) {
        self.init(
            deferred: .plain(DeferredFields(shape: shape)),
            legs: legs,
            distance: distance,
            expectedTravelTime: expectedTravelTime,
            typicalTravelTime: typicalTravelTime
        )
    }

    init(
        deferred: Deferred,
        legs: [RouteLeg],
        distance: LocationDistance,
        expectedTravelTime: TimeInterval,
        typicalTravelTime: TimeInterval?
    ) {
        self.deferred = deferred
        self.legs = legs
        self.distance = distance
        self.expectedTravelTime = expectedTravelTime
        self.typicalTravelTime = typicalTravelTime
        self.responseContainsSpeechLocale = false
    }

    /// Initializes a route from a decoder.
    ///
    /// - Precondition: If the decoder is decoding JSON data from an API response, the `Decoder.userInfo` dictionary
    /// must contain a ``RouteOptions`` or ``MatchOptions`` object in the ``Swift/CodingUserInfoKey/options`` key. If it
    /// does not, a ``DirectionsCodingError/missingOptions`` error is thrown.
    /// - Parameter decoder: The decoder of JSON-formatted API response data or a previously encoded ``Route`` object.
    public init(from decoder: Decoder) throws {
        guard let options = decoder.userInfo[.options] as? DirectionsOptions else {
            throw DirectionsCodingError.missingOptions
        }

        let container = try decoder.container(keyedBy: DirectionsCodingKey.self)
        var fields = DeferredFields()
        fields.tollPrices = try container.decodeIfPresent([TollPriceCoder].self, forKey: .route(.tollPrices))?
            .reduce(into: []) { $0.append(contentsOf: $1.tollPrices) }
        self.legs = try Self.decodeLegs(using: container, options: options)
        self.distance = try Self.decodeDistance(using: container)
        self.expectedTravelTime = try Self.decodeExpectedTravelTime(using: container)
        self.typicalTravelTime = try Self.decodeTypicalTravelTime(using: container)
        fields.shape = try Self.decodeShape(using: container)
        self.deferred = .plain(fields)
        self.speechLocale = try Self.decodeSpeechLocale(using: container)
        self.responseContainsSpeechLocale = try Self.decodeResponseContainsSpeechLocale(using: container)

        try decodeForeignMembers(notKeyedBy: CodingKeys.self, with: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DirectionsCodingKey.self)
        try container.encodeIfPresent(tollPrices.map { TollPriceCoder(tollPrices: $0) }, forKey: .route(.tollPrices))

        try encodeLegs(into: &container)
        try encodeShape(into: &container, options: encoder.userInfo[.options] as? DirectionsOptions)
        try encodeDistance(into: &container)
        try encodeExpectedTravelTime(into: &container)
        try encodeTypicalTravelTime(into: &container)
        try encodeSpeechLocale(into: &container)

        try encodeForeignMembers(notKeyedBy: CodingKeys.self, to: encoder)
    }

    /// List of calculated toll costs for this route.
    ///
    /// This property is set to `nil` unless request ``RouteOptions/includesTollPrices`` is set to `true`.
    public var tollPrices: [TollPrice]? {
        get { deferred.read(plain: { $0.tollPrices }, native: { $0.tollPrices }) }
        set { mutateDeferredFields { $0.tollPrices = newValue } }
    }
}

extension Route: CustomStringConvertible {
    public var description: String {
        return legs.map(\.name).joined(separator: " – ")
    }
}

extension DirectionsCodingKey {
    static func route(_ key: Route.CodingKeys) -> Self {
        .init(stringValue: key.rawValue)
    }
}

extension Route: Equatable {
    public static func == (lhs: Route, rhs: Route) -> Bool {
        return lhs.distance == rhs.distance &&
            lhs.expectedTravelTime == rhs.expectedTravelTime &&
            lhs.typicalTravelTime == rhs.typicalTravelTime &&
            lhs.speechLocale == rhs.speechLocale &&
            lhs.responseContainsSpeechLocale == rhs.responseContainsSpeechLocale &&
            lhs.legs == rhs.legs &&
            lhs.deferredFieldsEqual(rhs)
    }

    /// Short-circuits when both are `.native` and `isKnownEqual(to:)` holds: same table in the same buffer, or
    /// equal non-zero `hash` (0 means absent, so it never proves equality).
    private func deferredFieldsEqual(_ other: Route) -> Bool {
        if case .native(let lhs) = deferred, case .native(let rhs) = other.deferred, lhs.isKnownEqual(to: rhs) {
            return true
        }
        return shape == other.shape &&
            tollPrices.map { Set($0) } == other.tollPrices
            .map { Set($0) } // comparing sets to mitigate items reordering caused by custom Coding impl.
    }
}

// MARK: - Deferred fields

extension Route {
    /// Deferred fields of a route; a `.native` route reads them from the buffer on first access.
    /// Writes to stored properties, such as `legs` and scalars, keep the route `.native`.
    struct DeferredFields {
        var shape: Turf.LineString?
        var tollPrices: [TollPrice]?
        var foreignMembers: Turf.JSONObject = [:]
    }

    enum Deferred {
        case plain(DeferredFields)
        case native(any RouteNativeDeferredFields)

        func read<T>(plain: (DeferredFields) -> T, native: (any RouteNativeDeferredFields) -> T) -> T {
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

    /// The first write to a field in ``DeferredFields`` turns a `.native` route into `.plain`.
    mutating func mutateDeferredFields(_ body: (inout DeferredFields) -> Void) {
        var fields: DeferredFields = switch deferred {
        case .plain(let plainFields): plainFields
        case .native(let nativeFields): nativeFields.materialize()
        }
        // Drops `deferred`'s reference so that `body` mutates the value in place.
        deferred = .plain(DeferredFields())
        body(&fields)
        deferred = .plain(fields)
    }
}

/// Deferred fields of a route backed by a native route object. Implemented next to the buffer readers so that
/// the models do not depend on them.
protocol RouteNativeDeferredFields: AnyObject, Sendable {
    var shape: Turf.LineString? { get }
    var tollPrices: [TollPrice]? { get }
    var foreignMembers: Turf.JSONObject { get }

    /// Builds every deferred field, reusing the ones that are already cached.
    func materialize() -> Route.DeferredFields

    /// `true` only when equality is proven without reading fields; `false` means "unknown".
    func isKnownEqual(to other: any RouteNativeDeferredFields) -> Bool
}
