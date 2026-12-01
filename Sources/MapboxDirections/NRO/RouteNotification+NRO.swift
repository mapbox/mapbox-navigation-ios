#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case initialTemp = "initial_temp"
    case finalTemp = "final_temp"
}

extension RouteNotification {
    init(nro notification: NRONotification, context: NROBuildContext) throws {
        let bytes = notification.unrecognizedProperties
        func rawString(_ key: CodingKeys) -> String? {
            FlexBuffers.string(forKey: key.stringValue, in: bytes)
        }

        guard let kind = NROEnums.notificationKind(notification.type, raw: { rawString(.type) }) else {
            throw NROBuildError.missingField(CodingKeys.type)
        }
        self.kind = Kind(rawValue: kind)
        self.subtype = notification.subtype
            .flatMap { value in NROEnums.notificationSubtype(value, raw: { rawString(.subtype) }) }
            .map { Subtype(rawValue: $0) }
        self.refreshType = NROEnums.notificationRefreshType(
            notification.refreshType,
            raw: { rawString(.refreshType) }
        ).map { RefreshType(rawValue: $0) }
        self.geometryIndex = notification.geometryIndex.map(Int.init)
        self.geometryIndexStart = notification.geometryIndexStart.map(Int.init)
        self.geometryIndexEnd = notification.geometryIndexEnd.map(Int.init)
        self.stationId = notification.stationId
        self.reason = notification.reason
        self.details = try notification.details.map { try Details(nro: $0, context: context) }

        var unmodeled = JSONObject()
        if let value = notification.initialTemp {
            unmodeled[NROKey.initialTemp.stringValue] = JSONValue.number(Double(value))
        }
        if let value = notification.finalTemp {
            unmodeled[NROKey.finalTemp.stringValue] = JSONValue.number(Double(value))
        }
        self.foreignMembers = context.foreignMembers(
            bytes,
            excluding: CodingKeys.self,
            adding: unmodeled
        )
    }
}

extension RouteNotification.Details {
    init(nro details: NRONotificationDetails, context: NROBuildContext) throws {
        guard !details.requestedValueIsNumber else {
            throw NROBuildError.invalidValue(field: CodingKeys.requestedValue, value: details.requestedValue)
        }
        guard !details.actualValueIsNumber else {
            throw NROBuildError.invalidValue(field: CodingKeys.actualValue, value: details.actualValue)
        }
        self.requestedValue = details.requestedValue
        self.actualValue = details.actualValue
        self.unit = details.unit
        self.message = details.message
        self.foreignMembers = context.foreignMembers(
            details.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }
}

extension NROEnums {
    static func notificationKind(_ value: NRONotificationType, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .violation: return "violation"
            case .alert: return "alert"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }

    static func notificationRefreshType(
        _ value: NRONotificationRefreshType,
        raw: () -> String?
    ) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .static_: return "static"
            case .dynamic_: return "dynamic"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }

    static func notificationSubtype(_ value: NRONotificationSubtype, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .maxheight: return "maxHeight"
            case .maxwidth: return "maxWidth"
            case .maxweight: return "maxWeight"
            case .unpaved: return "unpaved"
            case .pointexclusion: return "pointExclusion"
            case .countrybordercrossing: return "countryBorderCrossing"
            case .statebordercrossing: return "stateBorderCrossing"
            case .evminchargeatchargingstation: return "evMinChargeAtChargingStation"
            case .evminchargeatdestination: return "evMinChargeAtDestination"
            case .tunnel: return "tunnel"
            case .evinsufficientcharge: return "evInsufficientCharge"
            case .evstationunavailable: return "stationUnavailable"
            case .batterypreconditioningrange: return "battery_preconditioning_range"
            case .unnecessarychargingatnextupcs: return "unnecessaryChargingAtNextUPCS"
            case .unnecessarychargingatnextcpoi: return "unnecessaryChargingAtNextCPOI"
            case .vignette: return "vignette"
            case .betterstationspossible: return "betterStationsPossible"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }
}
#endif
