#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case trafficCodes = "traffic_codes"
    case jarticCauseCode = "jartic_cause_code"
    case jarticRegulationCode = "jartic_regulation_code"
}

extension Incident {
    init(nro incident: NROIncident, context: NROBuildContext) throws {
        let bytes = incident.unrecognizedProperties
        func rawString(_ key: CodingKeys) -> String? {
            FlexBuffers.string(forKey: key.stringValue, in: bytes)
        }

        self.identifier = try context.require(incident.id, CodingKeys.identifier)
        self.rawKind = try context.require(
            NROEnums.incidentKind(incident.type, raw: { rawString(.type) }),
            CodingKeys.type
        )
        self.description = try context.require(incident.description, CodingKeys.description)
        self.creationDate = try Self.date(incident.creationTime, field: .creationDate, context: context)
        self.startDate = try Self.date(incident.startTime, field: .startDate, context: context)
        self.endDate = try Self.date(incident.endTime, field: .endDate, context: context)

        if let value = incident.impact {
            // An unrecognized impact makes `Impact`'s decoding throw on the JSON path.
            self.impact = try context.require(
                NROEnums.incidentImpact(value, raw: { rawString(.impact) }),
                CodingKeys.impact
            )
        }
        self.subtype = incident.subType
        self.subtypeDescription = incident.subTypeDescription
        self.alertCodes = Set(incident.alertcCodes.map { Int($0) })
        self.lanesBlocked = incident.hasLanesBlocked
            ? BlockedLanes(descriptions: context.array(count: incident.lanesBlockedCount) {
                incident.lanesBlocked(at: $0)
            })
            : nil

        let start = try Int(context.require(incident.geometryIndexStart, CodingKeys.geometryIndexStart))
        let end = try Int(context.require(incident.geometryIndexEnd, CodingKeys.geometryIndexEnd))
        guard start >= 0, start <= end else {
            throw NROBuildError.invalidValue(field: CodingKeys.geometryIndexEnd, value: "\(start)..<\(end)")
        }
        self.shapeIndexRange = start..<end

        self.countryCodeAlpha3 = incident.countryCodeAlpha3
        self.countryCode = incident.countryCodeAlpha2
        self.roadIsClosed = incident.closed
        self.longDescription = incident.longDescription
        self.numberOfBlockedLanes = incident.numLanesBlocked.map(Int.init)
        if let congestion = incident.congestion {
            // 101 is the service value for "no congestion calculated".
            let value = Int(congestion.value)
            self.congestionLevel = value == 101 ? nil : value
            self.congestionForeignMembers = context.foreignMembers(
                congestion.unrecognizedProperties,
                excluding: CongestionContainer.CodingKeys.self
            )
        } else {
            self.congestionLevel = nil
        }
        self.affectedRoadNames = incident.hasAffectedRoadNames
            ? context.array(count: incident.affectedRoadNamesCount) { incident.affectedRoadNames(at: $0) }
            : nil

        self.foreignMembers = context.foreignMembers(
            bytes,
            excluding: CodingKeys.self,
            adding: Self.unmodeledMembers(of: incident)
        )
    }

    private static func date(_ string: String?, field: CodingKeys, context: NROBuildContext) throws -> Date {
        let string = try context.require(string, field)
        guard let date = context.iso8601Formatter.date(from: string) else {
            throw NROBuildError.invalidValue(field: field, value: string)
        }
        return date
    }

    /// `traffic_codes` is a schema table without a Swift counterpart.
    private static func unmodeledMembers(of incident: NROIncident) -> JSONObject {
        var members = JSONObject()
        if let codes = incident.trafficCodes {
            var extra = JSONObject()
            if let value = codes.jarticCauseCode {
                extra[NROKey.jarticCauseCode.stringValue] = JSONValue.number(Double(value))
            }
            if let value = codes.jarticRegulationCode {
                extra[NROKey.jarticRegulationCode.stringValue] = JSONValue.number(Double(value))
            }
            let object = FlexBuffers.jsonObject(codes.unrecognizedProperties, adding: extra) ?? extra
            members[NROKey.trafficCodes.stringValue] = JSONValue.object(object)
        }
        return members
    }
}

extension NROEnums {
    static func incidentKind(_ value: NROIncidentType, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .accident: return "accident"
            case .congestion: return "congestion"
            case .construction: return "construction"
            case .disabledvehicle: return "disabled_vehicle"
            case .lanerestriction: return "lane_restriction"
            case .masstransit: return "mass_transit"
            case .miscellaneous: return "miscellaneous"
            case .othernews: return "other_news"
            case .plannedevent: return "planned_event"
            case .roadclosure: return "road_closure"
            case .roadhazard: return "road_hazard"
            case .weather: return "weather"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }

    static func incidentImpact(_ value: NROIncidentImpact, raw: () -> String?) -> Incident.Impact? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .unknownimpact: return .unknown
            case .critical: return .critical
            case .major: return .major
            case .minor: return .minor
            case .low: return .low
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { Incident.Impact(rawValue: $0) }
        }
    }
}
#endif
