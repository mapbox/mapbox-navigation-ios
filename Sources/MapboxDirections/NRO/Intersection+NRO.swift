#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case tunnelName = "tunnel_name"
    case formOfWay = "form_of_way"
    case geometries
    case access
    case elevated
    case bridges
    case mergingArea = "merging_area"
    case type
    case duration
}

extension Intersection {
    /// - Important: `regionCode` stays `nil`; `RouteStep.nroIntersections` resolves it from the leg's admins.
    init(nro intersection: NROStepIntersection, context: NROBuildContext) throws {
        let coordinate = try context.require(intersection.location, CodingKeys.location)
        self.location = LocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)

        guard intersection.hasBearings else { throw NROBuildError.missingField(CodingKeys.headings) }
        self.headings = intersection.bearings.map { LocationDirection($0) }

        guard intersection.hasEntry else { throw NROBuildError.missingField(CodingKeys.outletIndexes) }
        self.outletIndexes = IndexSet(intersection.entry.enumerated().filter { $0.element }.map { $0.offset })

        self.outletIndex = intersection.outIndex.map(Int.init)
        self.approachIndex = intersection.inIndex.map(Int.init)

        if intersection.hasLanes {
            let lanes: [Lane] = try context.array(count: intersection.lanesCount) { index in
                try intersection.lanes(at: index).map { try Lane(nro: $0, context: context) }
            }
            self.lanesForeignMembers = lanes.map(\.foreignMembers)
            // Lanes at one intersection may differ in indications, so each keeps its own.
            let laneValidIndications = lanes.map(\.validIndication)
            let usableApproachLanes = lanes.indices { $0.isValid }
            let preferredApproachLanes = lanes.indices { $0.isActive ?? false }
            self.approachLanes = lanes.map(\.indications)
            self.usableApproachLanes = usableApproachLanes
            self.preferredApproachLanes = preferredApproachLanes
            self.laneValidIndications = laneValidIndications
            self._usableLaneIndication = Intersection.collapsedLaneIndication(
                laneValidIndications: laneValidIndications,
                usableApproachLanes: usableApproachLanes,
                preferredApproachLanes: preferredApproachLanes
            )
        } else {
            self.approachLanes = nil
            self.usableApproachLanes = nil
            self.preferredApproachLanes = nil
            self.laneValidIndications = nil
            self._usableLaneIndication = nil
        }

        if intersection.hasClasses {
            let descriptions: [String] = context.array(count: intersection.classesCount) { index in
                guard let wrapper = intersection.classes(at: index) else { return nil }
                return NROEnums.roadClass(wrapper.value, raw: { wrapper.unrecognizedValue })
            }
            self.outletRoadClasses = RoadClasses(from: descriptions)
        } else {
            self.outletRoadClasses = nil
        }

        self.tollCollection = try intersection.tollCollection.map { try TollCollection(nro: $0, context: context) }
        self.tunnelName = nil
        self.outletMapboxStreetsRoadClass = intersection.mapboxStreetsV8?.class_
            .flatMap { MapboxStreetsRoadClass(rawValue: $0) }
        self.isUrban = intersection.isUrban
        self.restStop = try intersection.restStop.map { try RestStop(nro: $0, context: context) }
        self.railroadCrossing = intersection.railwayCrossing
        self.trafficSignal = intersection.trafficSignal
        self.stopSign = intersection.stopSign
        self.yieldSign = intersection.yieldSign
        self.interchange = intersection.interchange.map { Interchange(name: $0.name) }
        self.junction = intersection.junction.map { Junction(name: $0.name) }

        self.foreignMembers = context.foreignMembers(
            intersection.unrecognizedProperties,
            excluding: CodingKeys.self,
            adding: Self.unmodeledMembers(of: intersection)
        )
    }

    /// Schema fields that `Intersection` does not model, so the JSON path only has them as foreign members.
    private static func unmodeledMembers(of intersection: NROStepIntersection) -> JSONObject {
        var members = JSONObject()
        if let tunnelName = intersection.tunnelName {
            members[NROKey.tunnelName.stringValue] = JSONValue.string(tunnelName)
        }
        if intersection.hasFormOfWay {
            let formOfWay = (0..<intersection.formOfWayCount).map { index -> JSONValue? in
                intersection.formOfWay(at: index).map { .string($0) }
            }
            members[NROKey.formOfWay.stringValue] = JSONValue.array(formOfWay)
        }
        if intersection.hasGeometries {
            let geometries = (0..<intersection.geometriesCount).map { index -> JSONValue? in
                guard let geometry = intersection.geometries(at: index), !geometry.isNull else { return nil }
                return geometry.value.map { .string($0) }
            }
            members[NROKey.geometries.stringValue] = JSONValue.array(geometries)
        }
        if intersection.hasAccess {
            members[NROKey.access.stringValue] = JSONValue.numbers(intersection.access)
        }
        if intersection.hasElevated {
            members[NROKey.elevated.stringValue] = JSONValue
                .array(intersection.elevated.map { (value: Bool) -> JSONValue? in .boolean(value) })
        }
        if intersection.hasBridges {
            members[NROKey.bridges.stringValue] = JSONValue
                .array(intersection.bridges.map { (value: Bool) -> JSONValue? in .boolean(value) })
        }
        if let mergingArea = intersection.mergingArea {
            let bytes = mergingArea.unrecognizedProperties
            let typeKey = NROKey.type.stringValue
            var area = FlexBuffers.jsonObject(bytes, excluding: [typeKey]) ?? [:]
            if let type = mergingArea.type,
               let raw = NROEnums.mergingAreaType(type, raw: { FlexBuffers.string(forKey: typeKey, in: bytes) })
            {
                area[typeKey] = JSONValue.string(raw)
            }
            members[NROKey.mergingArea.stringValue] = JSONValue.object(area)
        }
        if let duration = intersection.duration {
            members[NROKey.duration.stringValue] = JSONValue.number(duration)
        }
        return members
    }
}

extension NROEnums {
    static func roadClass(_ value: NRORoadClass, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .toll: return "toll"
            case .ferry: return "ferry"
            case .restricted: return "restricted"
            case .motorway: return "motorway"
            case .tunnel: return "tunnel"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }

    static func mergingAreaType(_ value: NROMergingAreaType, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .fromleft: return "from_left"
            case .fromright: return "from_right"
            case .frombothsides: return "from_both_sides"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }
}
#endif
