#if canImport(_MapboxDirectionsNRO)
import _MapboxNavigationTestHelpers
import CoreLocation
import Foundation
@_spi(MapboxInternal) @_spi(ExperimentalMapboxAPI) import MapboxDirections
@_spi(MapboxInternal) @testable import MapboxNavigationCore
import MapboxNavigationNative_Private
import Turf
import XCTest

/// Builds every fixture route through the `toJson()` + `JSONDecoder` path and through the native route object path,
/// then compares the results.
final class NROParityTests: XCTestCase {
    // MARK: - Tests

    func testDirectionsFixturesParity() throws {
        let fixtures = try FixtureLocation.directionsFixtures()
        for fixture in fixtures {
            XCTContext.runActivity(named: fixture.name) { _ in
                do {
                    try verify(fixture, matching: false)
                } catch {
                    XCTFail("\(fixture.name): \(error)")
                }
            }
        }
    }

    func testMapMatchingFixturesParity() throws {
        let fixtures = try FixtureLocation.mapMatchingFixtures()
        for fixture in fixtures {
            XCTContext.runActivity(named: fixture.name) { _ in
                do {
                    try verify(fixture, matching: true)
                } catch {
                    XCTFail("\(fixture.name): \(error)")
                }
            }
        }
    }

    func testFlagOnConverterClientMatchesFactory() async throws {
        let fixtures = try FixtureLocation.directionsFixtures()
            .filter { ["short-route", "all-fields-coverage", "multileg-road-objects-japan"].contains($0.name) }
        XCTAssertFalse(fixtures.isEmpty)

        var client = RouteResponseConverterClient.liveValue
        client.nativeRouteObject = true

        for fixture in fixtures {
            let data = try Data(contentsOf: fixture.url)
            let request = try Request(data: data, matching: false)
            let interfaces = try Self.parse(data, request: request)

            for (index, interface) in interfaces.enumerated() {
                let label = "\(fixture.name) route \(index)"
                let requestURL = try XCTUnwrap(URL(string: interface.getRequestUri()))
                let credentials = Credentials(requestURL: requestURL)

                let viaClient = try await client(interface, request.responseOptions)
                let viaFactory = try RouteResponse.nativeRouteObject(
                    data: interface.getDirectionsRouteContext().getData().data as NSData,
                    options: request.responseOptions,
                    credentials: credentials
                )

                XCTAssertEqual(viaClient.routes?.first, viaFactory.routes?.first, label)
                let clientTree = try Self.encodedTree(viaClient, request: request, credentials: credentials)
                let factoryTree = try Self.encodedTree(viaFactory, request: request, credentials: credentials)
                let differ = TreeDiffer(unorderedPaths: Allowlist.unorderedPaths)
                differ.diff(json: clientTree, native: factoryTree, path: "")
                XCTAssertTrue(differ.mismatches.isEmpty, "\(label)\n\(Self.render(differ.mismatches))")
            }
        }
    }

    // MARK: - Verification

    private func verify(_ fixture: Fixture, matching: Bool) throws {
        let data = try Data(contentsOf: fixture.url)
        let request = try Request(data: data, matching: matching)
        let interfaces = try Self.parse(data, request: request)

        for (index, interface) in interfaces.enumerated() {
            let label = "\(fixture.name) route \(index)"
            let failures = try Self.compare(interface, request: request)
            if !failures.isEmpty {
                XCTFail("\(label)\n\(failures.joined(separator: "\n"))")
            }
        }
    }

    private static let credentials: Credentials = .mock()
    private static let reportedMismatchLimit = 20

    /// Returns the human-readable failures of one route; empty when both paths agree.
    private static func compare(_ interface: any RouteInterface, request: Request) throws -> [String] {
        var failures: [String] = []

        let jsonData = interface.toJson().data
        guard !jsonData.isEmpty else { return ["toJson() returned no data"] }

        let decoder = JSONDecoder()
        decoder.userInfo[.options] = request.directionsOptions
        decoder.userInfo[.credentials] = credentials
        decoder.userInfo[.includesForeignMembers] = true
        let jsonResponse = try decoder.decode(RouteResponse.self, from: jsonData)

        var nativeResponse = try RouteResponse.nativeRouteObject(
            data: interface.getDirectionsRouteContext().getData().data as NSData,
            options: request.responseOptions,
            credentials: credentials,
            includesForeignMembers: true
        )

        guard let jsonRoute = jsonResponse.routes?.first, var nativeRoute = nativeResponse.routes?.first else {
            return [
                "a path produced no route (json: \(jsonResponse.routes?.count ?? -1), "
                    + "native: \(nativeResponse.routes?.count ?? -1))",
            ]
        }

        // Allowlist: an explicit `"voiceLocale": null` sets the flag on the JSON path only (see `Route+NRO.swift`).
        if jsonRoute.responseContainsSpeechLocale, jsonRoute.speechLocale == nil,
           !nativeRoute.responseContainsSpeechLocale, nativeRoute.speechLocale == nil
        {
            nativeRoute.responseContainsSpeechLocale = true
        }
        nativeResponse.routes = [nativeRoute]

        var mismatches: [Mismatch] = []

        // Encoded without foreign members: the JSON path keeps schema-consumed keys in `foreignMembers`, and the
        // encoder would write those over the modeled values.
        let modelDiffer = TreeDiffer(unorderedPaths: Allowlist.unorderedPaths)
        try modelDiffer.diff(
            json: encodedTree(jsonResponse, request: request, credentials: credentials),
            native: encodedTree(nativeResponse, request: request, credentials: credentials),
            path: ""
        )
        mismatches += modelDiffer.mismatches

        // An owner with no foreign members on one side is an empty object there, so that the allowlist can match
        // single keys.
        let jsonForeign = foreignMembersTree(of: jsonResponse)
        let nativeForeign = foreignMembersTree(of: nativeResponse)
        let owners = Set(jsonForeign.keys).union(nativeForeign.keys)
        let foreignDiffer = TreeDiffer(unorderedPaths: [])
        foreignDiffer.diff(
            json: Dictionary(uniqueKeysWithValues: owners.map { ($0, jsonForeign[$0] ?? [String: Any]()) }),
            native: Dictionary(uniqueKeysWithValues: owners.map { ($0, nativeForeign[$0] ?? [String: Any]()) }),
            path: ""
        )
        mismatches += foreignDiffer.mismatches

        let unexpected = mismatches.filter { Allowlist.reason(for: $0) == nil }
        if !unexpected.isEmpty {
            failures.append(
                "\(unexpected.count) mismatching key path(s), first "
                    + "\(min(unexpected.count, reportedMismatchLimit)):\n\(render(unexpected))"
            )
        }

        // `Route ==` compares coordinates exactly, and NavNative's polyline decoding differs from Swift's in the last
        // bits; the encoded trees hide that because they re-encode geometry as a polyline. The reflective diff
        // compares every stored property, encoded or not, with the tree diff's tolerance.
        if jsonRoute != nativeRoute {
            let differences = StoredPropertyDiffer.diff(jsonRoute, nativeRoute, path: "route")
            if !differences.isEmpty {
                failures.append(
                    "Route == is false; first stored-property differences:\n"
                        + differences.prefix(reportedMismatchLimit).map { "  \($0)" }.joined(separator: "\n")
                )
            }
        }
        failures += try coordinateCountFailures(interface, request: request, jsonRoute: jsonRoute)
        return failures
    }

    /// `shapeCoordinateCount` must equal `shape?.coordinates.count` on every step, in both storage modes. The native
    /// route is built afresh so that the count is read from the buffer, before `shape` is cached.
    private static func coordinateCountFailures(
        _ interface: any RouteInterface,
        request: Request,
        jsonRoute: Route
    ) throws -> [String] {
        let fresh = try RouteResponse.nativeRouteObject(
            data: interface.getDirectionsRouteContext().getData().data as NSData,
            options: request.responseOptions,
            credentials: credentials
        )
        var failures: [String] = []
        for (mode, route) in [("native", fresh.routes?.first), ("plain", jsonRoute)] {
            guard let route else { continue }
            for (legIndex, leg) in route.legs.enumerated() {
                for (stepIndex, step) in leg.steps.enumerated() {
                    let count = step.shapeCoordinateCount
                    let expected = step.shape?.coordinates.count
                    if count != expected {
                        failures.append(
                            "\(mode) leg \(legIndex) step \(stepIndex): shapeCoordinateCount "
                                + "\(String(describing: count)) != \(String(describing: expected))"
                        )
                    }
                }
            }
        }
        return failures
    }

    private static func render(_ mismatches: [Mismatch]) -> String {
        mismatches.prefix(reportedMismatchLimit).map { mismatch in
            "  \(mismatch.path): json=\(describe(mismatch.json)) native=\(describe(mismatch.native))"
        }.joined(separator: "\n")
    }

    private static func describe(_ value: Any?) -> String {
        guard let value else { return "<absent>" }
        let text = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? String(describing: value)
        return text.count > 160 ? String(text.prefix(160)) + "..." : text
    }

    // MARK: - Parsing

    private static func parse(_ data: Data, request: Request) throws -> [any RouteInterface] {
        let url = Directions.url(forCalculating: request.directionsOptions, credentials: credentials).absoluteString
        let client = RouteParserClient.liveValue
        let parsed = request.isMatching
            ? client.parseMapMatchingResponseForResponseDataRef(.init(data: data), url, .online)
            : client.parseDirectionsResponseForResponseDataRef(.init(data: data), url, .online)
        guard parsed.isValue(), let routes = parsed.value as? [any RouteInterface], !routes.isEmpty else {
            throw ParityError.parsing(String(describing: parsed.error))
        }
        return routes
    }

    // MARK: - Trees

    private static func encodedTree(
        _ response: RouteResponse,
        request: Request,
        credentials: Credentials
    ) throws -> Any {
        let encoder = JSONEncoder()
        encoder.userInfo[.options] = request.directionsOptions
        encoder.userInfo[.credentials] = credentials
        return try JSONSerialization.jsonObject(with: encoder.encode(response), options: [.fragmentsAllowed])
    }

    /// Maps the key path of every non-empty `foreignMembers` in the response to its JSON form.
    private static func foreignMembersTree(of response: RouteResponse) -> [String: Any] {
        var tree: [String: Any] = [:]
        ForeignMembersCollector.record(response.foreignMembers, path: "foreignMembers", into: &tree)
        ForeignMembersCollector.collect(response.routes as Any, path: "routes", into: &tree)
        ForeignMembersCollector.collect(response.waypoints as Any, path: "waypoints", into: &tree)
        return tree
    }
}

// MARK: - Allowlist

/// Divergences accepted in the native builders. Everything else is a failure.
private enum Allowlist {
    struct Entry {
        let pattern: String
        let kind: Mismatch.Kind
        let reason: String
        var when: (@Sendable (Any?) -> Bool)?
    }

    /// Arrays compared as multisets.
    static let unorderedPaths: Set<String> = [
        // `TollPriceCoder` regroups prices, and the native builder emits them in buffer order.
        "routes[].toll_costs",
        // `Incident.alertCodes` is a `Set`, which `JSONEncoder` writes in arbitrary order.
        "routes[].legs[].incidents[].alertc_codes",
    ]

    /// Route keys `toJson()` writes that `Route` does not model; `Route.init(from:)` keeps them as foreign members.
    private static let routeUnmodeledKeys = ["refresh_ttl", "waypoints", "routeOptions"]

    private static let routeConsumedKeys = [
        "legs", "distance", "duration", "duration_typical", "geometry", "voiceLocale",
    ]

    private static let stepConsumedKeys = [
        "name", "ref", "exits", "destinations", "rotary_name", "rotary_pronunciation", "pronunciation", "geometry",
        "distance", "driving_side", "duration", "duration_typical", "bannerInstructions", "voiceInstructions",
        "intersections", "maneuver", "speedLimitSign", "speedLimitUnit", "mode",
    ]

    static let entries: [Entry] = {
        var entries: [Entry] = []
        for key in routeConsumedKeys {
            entries.append(Entry(
                pattern: "routes[].foreignMembers.\(key)",
                kind: .onlyInJSON,
                reason: "Route.init(from:) excludes only `toll_costs`, so the JSON path keeps the consumed key"
            ))
        }
        for key in routeUnmodeledKeys {
            entries.append(Entry(
                pattern: "routes[].foreignMembers.\(key)",
                kind: .onlyInJSON,
                reason: "the native builder reads modeled fields only; the JSON path keeps every unmodeled route key"
            ))
        }
        for key in stepConsumedKeys {
            entries.append(Entry(
                pattern: "routes[].legs[].steps[].foreignMembers.\(key)",
                kind: .onlyInJSON,
                reason: "RouteStep decodes foreign members twice, which re-adds every consumed key on the JSON path"
            ))
        }
        entries.append(Entry(
            pattern: "routes[].legs[].steps[].foreignMembers.weight",
            kind: .onlyInJSON,
            reason: "`weight` defaults to 1 in the buffer, so an explicit 1 cannot be recovered",
            when: { ($0 as? NSNumber)?.doubleValue == 1 }
        ))
        return entries
    }()

    static func reason(for mismatch: Mismatch) -> String? {
        let pattern = TreeDiffer.normalized(mismatch.path)
        return entries.first { entry in
            entry.pattern == pattern && entry.kind == mismatch.kind && (entry.when?(mismatch.json) ?? true)
        }?.reason
    }
}

// MARK: - Request

private struct Request {
    let responseOptions: ResponseOptions
    let directionsOptions: DirectionsOptions
    let isMatching: Bool

    /// Derives the options from the fixture's own waypoints, as the performance suite does.
    init(data: Data, matching: Bool) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParityError.fixture("not a JSON object")
        }
        self.isMatching = matching

        func coordinate(_ entry: Any?) -> (coordinate: CLLocationCoordinate2D, name: String?)? {
            guard let entry = entry as? [String: Any],
                  let location = entry["location"] as? [Double], location.count >= 2
            else { return nil }
            return (CLLocationCoordinate2D(latitude: location[1], longitude: location[0]), entry["name"] as? String)
        }

        let routesKey = matching ? "matchings" : "routes"
        let routes = root[routesKey] as? [[String: Any]] ?? []
        let firstRoute = routes.first

        let sources: [Any]
        if matching {
            sources = root["tracepoints"] as? [Any] ?? []
        } else {
            sources = (root["waypoints"] as? [Any]) ?? (firstRoute?["waypoints"] as? [Any]) ?? []
        }
        let points = sources.compactMap(coordinate)
        guard points.count >= 2 else { throw ParityError.fixture("fewer than two waypoints") }

        let options: DirectionsOptions
        if matching {
            let matchOptions = MatchOptions(coordinates: points.map(\.coordinate), profileIdentifier: .automobile)
            options = matchOptions
            self.responseOptions = .match(matchOptions)
        } else {
            var waypoints = points.map { Waypoint(coordinate: $0.coordinate, name: $0.name) }
            // Silent waypoints: fewer legs than waypoints; keep the leading intermediate ones as separators.
            let legCount = firstRoute?["legs"].flatMap { ($0 as? [Any])?.count } ?? waypoints.count - 1
            if legCount + 1 != waypoints.count, legCount >= 1 {
                for index in waypoints.indices.dropFirst().dropLast() {
                    waypoints[index].separatesLegs = index <= legCount - 1
                }
            }
            let routeOptions = RouteOptions(waypoints: waypoints, profileIdentifier: .automobileAvoidingTraffic)
            routeOptions.includesTollPrices = true
            options = routeOptions
            self.responseOptions = .route(routeOptions)
        }
        options.includesSteps = true
        options.routeShapeResolution = .full
        options.attributeOptions = [
            .closures, .distance, .expectedTravelTime, .speed, .congestionLevel, .maximumSpeedLimit,
            .numericCongestionLevel, .trafficTendency, .roadCamera,
        ]
        options.shapeFormat = Self.shapeFormat(geometry: firstRoute?["geometry"], firstPoint: points[0].coordinate)
        self.directionsOptions = options
    }

    /// Polyline precision is not recorded in the string, so it is resolved against the first waypoint. The corpus
    /// mixes polyline5 and polyline6; a wrong guess decodes without error and yields wrong coordinates.
    private static func shapeFormat(geometry: Any?, firstPoint: CLLocationCoordinate2D) -> RouteShapeFormat {
        if geometry is [String: Any] { return .geoJSON }
        guard let encoded = geometry as? String, let first = firstPolylineValues(encoded) else { return .polyline6 }

        func error(precision: Double) -> Double {
            abs(first.latitude / precision - firstPoint.latitude)
                + abs(first.longitude / precision - firstPoint.longitude)
        }
        return error(precision: 1e6) <= error(precision: 1e5) ? .polyline6 : .polyline
    }

    private static func firstPolylineValues(_ encoded: String) -> (latitude: Double, longitude: Double)? {
        let scalars = Array(encoded.unicodeScalars)
        var index = 0

        func next() -> Double? {
            var result = 0
            var shift = 0
            while index < scalars.count {
                let byte = Int(scalars[index].value) - 63
                index += 1
                result |= (byte & 0x1F) << shift
                shift += 5
                if byte < 0x20 {
                    return Double((result & 1) != 0 ? ~(result >> 1) : (result >> 1))
                }
            }
            return nil
        }

        guard let latitude = next(), let longitude = next() else { return nil }
        return (latitude, longitude)
    }
}

private enum ParityError: Error, CustomStringConvertible {
    case fixture(String)
    case parsing(String)

    var description: String {
        switch self {
        case .fixture(let message): return "unusable fixture: \(message)"
        case .parsing(let message): return "Navigation Native rejected the fixture: \(message)"
        }
    }
}

// MARK: - Fixtures

private struct Fixture {
    let name: String
    let url: URL
}

private enum FixtureLocation {
    private static let navigationRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // NRO
        .deletingLastPathComponent() // MapboxNavigationCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // mapbox-navigation-ios

    private static let workspaceRoot = navigationRoot.deletingLastPathComponent()

    private static let performanceFixtures = workspaceRoot
        .appendingPathComponent("Tests/RouteParsingPerformanceTests/Fixtures", isDirectory: true)

    private static let nativeData = workspaceRoot.deletingLastPathComponent()
        .appendingPathComponent("navigation-native/directions-route/tests/data", isDirectory: true)

    private static let nativeDirections = [
        "2-steps-route-geojson",
        "3-steps-route-geojson-first-step-0-distance",
        "4-steps-route-single-leg",
        "all_fields_coverage",
        "short-route-2-legs",
        "short-route-end-in-closure",
        "short_route",
        "long_route",
        "directions-response/directions-response-new-york-geojson",
        "directions-response/directions-response-new-york-polyline",
        "directions-response/directions-response-new-york-polyline6",
        "android/data/route_with_road_objects",
        "android/data/route_with_ic",
        "android/data/route_with_jct",
        "android/data/route_with_jartic_codes",
        "android/data/route_with_length",
        "android/data/route_with_multilingual_affected_road_names",
        "android/data/route_response_dc_very_short_silent_waypoints",
        "android/data/route_response_alternative_and_fork_point",
        "android/data/route_response_dc_short_with_alternative",
        "android/data/route_through_incident_6058002857835914_two_legs",
        "android/data/route_response_multileg_with_incidents",
        "android/data/ev_route_all_annotations",
        "android/data/san_diego_direction_route_reroute_with_custom_route_options",
        "android/data/multiple_routes",
        "android/data/walking_route_response_dc_very_short_two_legs",
        "android/data/cycling_route_response_dc_very_short",
        "android/data/route_response_with_many_waypoints",
        "android/data/route_response_unrecognized_properties_example",
        "android/data/ev_route_response_for_refresh_with_2_waypoints",
        "android/data/ev_routes_berlin",
        "refresh/incidents/directions-response-incidents",
        "refresh/ev-annotations/route-response-ev-annotations",
        "refresh/notifications/route-response-with-notifications",
        "refresh/steps/directions-response-steps",
        "refresh/ev-waypoints/directions-response-ev-waypoints",
    ]

    private static let nativeMatching = [
        "map-matching/map-matching-simple-response",
        "map-matching/map_matching_example",
        "map-matching/map_matching_response_no_waypoint_index",
    ]

    static func directionsFixtures() throws -> [Fixture] {
        try requireDirectory(performanceFixtures)
        try requireDirectory(nativeData)

        let performance = try FileManager.default
            .contentsOfDirectory(at: performanceFixtures, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { Fixture(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
        return performance + nativeDirections.map(nativeFixture)
    }

    static func mapMatchingFixtures() throws -> [Fixture] {
        try requireDirectory(nativeData)
        return nativeMatching.map(nativeFixture)
    }

    private static func nativeFixture(_ relativePath: String) -> Fixture {
        Fixture(name: "nn/\(relativePath)", url: nativeData.appendingPathComponent(relativePath + ".json"))
    }

    private static func requireDirectory(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Fixture directory \(url.path) is not reachable from this checkout")
        }
    }
}

// MARK: - Foreign members

private enum ForeignMembersCollector {
    static func collect(_ value: Any, path: String, into tree: inout [String: Any]) {
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            if let child = mirror.children.first {
                collect(child.value, path: path, into: &tree)
            }
        case .collection:
            // Skips coordinate and number arrays; geometry would otherwise dominate the walk.
            guard let first = mirror.children.first, isTraversable(first.value) else { return }
            for (index, child) in mirror.children.enumerated() {
                collect(child.value, path: "\(path)[\(index)]", into: &tree)
            }
        case .struct, .class, .enum:
            guard String(reflecting: type(of: value)).hasPrefix("MapboxDirections.") else { return }
            for child in ModelChildren.of(value) {
                guard let label = child.label else { continue }
                let childPath = "\(path).\(label)"
                if label.lowercased().hasSuffix("foreignmembers") {
                    record(child.value, path: childPath, into: &tree)
                } else {
                    collect(child.value, path: childPath, into: &tree)
                }
            }
        default:
            return
        }
    }

    static func record(_ value: Any, path: String, into tree: inout [String: Any]) {
        if let object = value as? JSONObject {
            guard !object.isEmpty, let converted = jsonTree(object) else { return }
            tree[path] = converted
        } else if let objects = value as? [JSONObject] {
            for (index, object) in objects.enumerated() {
                record(object, path: "\(path)[\(index)]", into: &tree)
            }
        }
    }

    private static func isTraversable(_ element: Any) -> Bool {
        let name = String(reflecting: type(of: element))
        return name.hasPrefix("MapboxDirections.") || name.hasPrefix("Swift.Optional") || name.hasPrefix("Swift.Array")
    }

    private static func jsonTree(_ object: JSONObject) -> Any? {
        guard let data = try? JSONEncoder().encode(object) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }
}

// MARK: - Tree diff

private struct Mismatch {
    enum Kind { case onlyInJSON, onlyInNative, changed }

    let path: String
    let kind: Kind
    let json: Any?
    let native: Any?
}

private final class TreeDiffer {
    /// Last-bit differences of the polyline decoding are expected; the absolute floor covers values near zero.
    private static let relativeTolerance = 1e-9
    // Swift's polyline decoding accumulates ~1e-12 of error per coordinate, which near zero exceeds the relative
    // tolerance; 1e-9 (about 0.1 mm in degrees) is far below any meaningful route value.
    private static let absoluteTolerance = 1e-9
    private static let mismatchCap = 5000

    private let unorderedPaths: Set<String>
    private(set) var mismatches: [Mismatch] = []

    init(unorderedPaths: Set<String>) {
        self.unorderedPaths = unorderedPaths
    }

    static func normalized(_ path: String) -> String {
        path.replacingOccurrences(of: "\\[\\d+\\]", with: "[]", options: .regularExpression)
    }

    func diff(json: Any, native: Any, path: String) {
        guard mismatches.count < Self.mismatchCap else { return }

        switch (json, native) {
        case (let json as [String: Any], let native as [String: Any]):
            for key in Set(json.keys).union(native.keys).sorted() {
                let childPath = path.isEmpty ? key : "\(path).\(key)"
                switch (json[key], native[key]) {
                case (let jsonValue?, let nativeValue?):
                    diff(json: jsonValue, native: nativeValue, path: childPath)
                case (let jsonValue?, nil):
                    mismatches.append(Mismatch(path: childPath, kind: .onlyInJSON, json: jsonValue, native: nil))
                case (nil, let nativeValue?):
                    mismatches.append(Mismatch(path: childPath, kind: .onlyInNative, json: nil, native: nativeValue))
                case (nil, nil):
                    break
                }
            }
        case (let json as [Any], let native as [Any]):
            var json = json
            var native = native
            if unorderedPaths.contains(Self.normalized(path)) {
                json.sort { Self.canonical($0) < Self.canonical($1) }
                native.sort { Self.canonical($0) < Self.canonical($1) }
            }
            if json.count != native.count {
                mismatches.append(Mismatch(
                    path: "\(path).count",
                    kind: .changed,
                    json: json.count,
                    native: native.count
                ))
            }
            for index in 0..<min(json.count, native.count) {
                diff(json: json[index], native: native[index], path: "\(path)[\(index)]")
            }
        case (let json as NSNumber, let native as NSNumber):
            if !Self.numbersEqual(json, native) {
                mismatches.append(Mismatch(path: path, kind: .changed, json: json, native: native))
            }
        case (let json as String, let native as String):
            if json != native {
                mismatches.append(Mismatch(path: path, kind: .changed, json: json, native: native))
            }
        case (is NSNull, is NSNull):
            break
        default:
            mismatches.append(Mismatch(path: path, kind: .changed, json: json, native: native))
        }
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func numbersEqual(_ lhs: NSNumber, _ rhs: NSNumber) -> Bool {
        if isBoolean(lhs) || isBoolean(rhs) {
            return isBoolean(lhs) && isBoolean(rhs) && lhs.boolValue == rhs.boolValue
        }
        return doublesEqual(lhs.doubleValue, rhs.doubleValue)
    }

    static func doublesEqual(_ a: Double, _ b: Double) -> Bool {
        if a == b || (a.isNaN && b.isNaN) { return true }
        return abs(a - b) <= max(relativeTolerance * max(abs(a), abs(b)), absoluteTolerance)
    }

    private static func canonical(_ value: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? String(describing: value)
    }
}

// MARK: - Stored-property diff

/// The children of a value for the reflective walks. `Route`, `RouteLeg` and `RouteStep` keep their fields behind an
/// internal storage that differs between native and plain nodes, so they are read through their public accessors,
/// which is what clients see. `segmentRangesByStep` is derived from `steps` and left out.
private enum ModelChildren {
    typealias Child = (label: String?, value: Any)

    static func of(_ value: Any) -> [Child] {
        switch value {
        case let route as Route:
            return [
                ("shape", route.shape as Any),
                ("legs", route.legs),
                ("distance", route.distance),
                ("expectedTravelTime", route.expectedTravelTime),
                ("typicalTravelTime", route.typicalTravelTime as Any),
                ("speechLocale", route.speechLocale as Any),
                ("fetchStartDate", route.fetchStartDate as Any),
                ("responseEndDate", route.responseEndDate as Any),
                ("responseContainsSpeechLocale", route.responseContainsSpeechLocale),
                ("foreignMembers", route.foreignMembers),
                ("tollPrices", route.tollPrices as Any),
            ]
        case let leg as RouteLeg:
            return [
                ("source", leg.source as Any),
                ("destination", leg.destination as Any),
                ("steps", leg.steps),
                ("name", leg.name),
                ("distance", leg.distance),
                ("expectedTravelTime", leg.expectedTravelTime),
                ("typicalTravelTime", leg.typicalTravelTime as Any),
                ("profileIdentifier", leg.profileIdentifier),
                ("roadCameras", leg.roadCameras as Any),
                ("segmentDistances", leg.segmentDistances as Any),
                ("expectedSegmentTravelTimes", leg.expectedSegmentTravelTimes as Any),
                ("segmentSpeeds", leg.segmentSpeeds as Any),
                ("segmentCongestionLevels", leg.segmentCongestionLevels as Any),
                ("segmentNumericCongestionLevels", leg.segmentNumericCongestionLevels as Any),
                ("segmentMaximumSpeedLimits", leg.segmentMaximumSpeedLimits as Any),
                ("closures", leg.closures as Any),
                ("trafficTendencies", leg.trafficTendencies as Any),
                ("administrativeRegions", leg.administrativeRegions as Any),
                ("incidents", leg.incidents as Any),
                ("notifications", leg.notifications as Any),
                ("viaWaypoints", leg.viaWaypoints as Any),
                ("foreignMembers", leg.foreignMembers),
                ("attributesForeignMembers", leg.attributesForeignMembers),
            ]
        case let step as RouteStep:
            return [
                ("foreignMembers", step.foreignMembers),
                ("maneuverForeignMembers", step.maneuverForeignMembers),
                ("shape", step.shape as Any),
                ("transportType", step.transportType),
                ("maneuverLocation", step.maneuverLocation),
                ("maneuverType", step.maneuverType),
                ("maneuverDirection", step.maneuverDirection as Any),
                ("instructions", step.instructions),
                ("initialHeading", step.initialHeading as Any),
                ("finalHeading", step.finalHeading as Any),
                ("drivingSide", step.drivingSide),
                ("exitIndex", step.exitIndex as Any),
                ("exitCodes", step.exitCodes as Any),
                ("exitNames", step.exitNames as Any),
                ("phoneticExitNames", step.phoneticExitNames as Any),
                ("distance", step.distance),
                ("expectedTravelTime", step.expectedTravelTime),
                ("typicalTravelTime", step.typicalTravelTime as Any),
                ("names", step.names as Any),
                ("phoneticNames", step.phoneticNames as Any),
                ("codes", step.codes as Any),
                ("destinationCodes", step.destinationCodes as Any),
                ("destinations", step.destinations as Any),
                ("intersections", step.intersections as Any),
                ("administrativeAreaContainerByIntersection", step.administrativeAreaContainerByIntersection as Any),
                ("segmentIndicesByIntersection", step.segmentIndicesByIntersection as Any),
                ("speedLimitSignStandard", step.speedLimitSignStandard as Any),
                ("speedLimitUnit", step.speedLimitUnit as Any),
                ("instructionsSpokenAlongStep", step.instructionsSpokenAlongStep as Any),
                ("instructionsDisplayedAlongStep", step.instructionsDisplayedAlongStep as Any),
            ]
        default:
            return Array(Mirror(reflecting: value).children)
        }
    }
}

/// Walks two values with `Mirror` and reports stored properties that differ, comparing floating-point leaves with
/// `TreeDiffer`'s tolerance and sets independently of order.
private enum StoredPropertyDiffer {
    private static let cap = 50

    static func diff(_ lhs: Any, _ rhs: Any, path: String) -> [String] {
        var differences: [String] = []
        walk(lhs, rhs, path: path, into: &differences)
        return differences
    }

    private static func walk(_ lhs: Any, _ rhs: Any, path: String, into differences: inout [String]) {
        guard differences.count < cap else { return }

        if let a = lhs as? Double, let b = rhs as? Double {
            if !TreeDiffer.doublesEqual(a, b) { differences.append("\(path): json=\(a) native=\(b)") }
            return
        }

        let left = Mirror(reflecting: lhs)
        let right = Mirror(reflecting: rhs)

        if left.displayStyle == .set || left.displayStyle == .dictionary {
            let a = left.children.map { String(describing: $0.value) }.sorted()
            let b = right.children.map { String(describing: $0.value) }.sorted()
            if a != b { differences.append("\(path): json=\(a.prefix(5)) native=\(b.prefix(5))") }
            return
        }

        let leftChildren = ModelChildren.of(lhs)
        let rightChildren = ModelChildren.of(rhs)
        if leftChildren.isEmpty, rightChildren.isEmpty {
            let a = String(describing: lhs)
            let b = String(describing: rhs)
            if a != b { differences.append("\(path): json=\(a.prefix(80)) native=\(b.prefix(80))") }
            return
        }
        guard leftChildren.count == rightChildren.count else {
            differences.append("\(path): json has \(leftChildren.count) children, native \(rightChildren.count)")
            return
        }
        for (index, (a, b)) in zip(leftChildren, rightChildren).enumerated() {
            let label = a.label ?? "[\(index)]"
            // Lazy storage reflects whether the property was read, not the value. Foreign members are outside
            // `Route ==` and have their own allowlisted diff.
            if label.hasPrefix("$__lazy_storage_$_") || label.hasSuffix("oreignMembers") { continue }
            if left.displayStyle == .enum, a.label != b.label {
                differences.append("\(path): json=.\(a.label ?? "?") native=.\(b.label ?? "?")")
                continue
            }
            walk(a.value, b.value, path: "\(path).\(label)", into: &differences)
        }
    }
}
#endif
