#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case access
    case paymentMethods = "payment_methods"
    case designated
}

extension Lane {
    init(nro lane: NROIntersectionLanes, context: NROBuildContext) throws {
        let bytes = lane.unrecognizedProperties
        let descriptions: [String] = context.array(count: lane.indicationsCount) { index in
            guard let wrapper = lane.indications(at: index) else { return nil }
            return NROEnums.laneIndication(wrapper.value, raw: { wrapper.unrecognizedValue })
        }
        // An unknown indication makes `LaneIndication.init(from:)` throw on the JSON path, too.
        guard let indications = LaneIndication(descriptions: descriptions) else {
            throw NROBuildError.invalidValue(field: CodingKeys.indications, value: descriptions.joined(separator: ","))
        }
        self.indications = indications
        self.isValid = try context.require(lane.valid, CodingKeys.valid)
        self.isActive = lane.active
        self.validIndication = lane.validIndication.map { value in
            NROEnums.laneIndication(
                value,
                raw: { FlexBuffers.string(forKey: CodingKeys.preferred.stringValue, in: bytes) }
            )
            .flatMap { ManeuverDirection(rawValue: $0) } ?? .undefined
        }
        self.foreignMembers = context.foreignMembers(
            bytes,
            excluding: CodingKeys.self,
            adding: Self.unmodeledMembers(of: lane)
        )
    }

    private static func unmodeledMembers(of lane: NROIntersectionLanes) -> JSONObject {
        var members = JSONObject()
        if lane.hasPaymentMethods {
            let methods: [JSONValue?] = (0..<lane.paymentMethodsCount).map { index -> JSONValue? in
                guard let wrapper = lane.paymentMethods(at: index),
                      let raw = NROEnums.lanePaymentMethod(wrapper.value, raw: { wrapper.unrecognizedValue })
                else { return nil }
                return .string(raw)
            }
            members[NROKey.paymentMethods.stringValue] = JSONValue.array(methods)
        }
        if let access = lane.access {
            var object = FlexBuffers.jsonObject(access.unrecognizedProperties) ?? [:]
            if access.hasDesignated {
                let designated: [JSONValue?] = (0..<access.designatedCount).map { index -> JSONValue? in
                    guard let wrapper = access.designated(at: index),
                          let raw = NROEnums.designatedVehicleType(wrapper.value, raw: { wrapper.unrecognizedValue })
                    else { return nil }
                    return .string(raw)
                }
                object[NROKey.designated.stringValue] = JSONValue.array(designated)
            }
            members[NROKey.access.stringValue] = JSONValue.object(object)
        }
        return members
    }
}

extension NROEnums {
    /// The JSON string of a lane indication. It is also a valid `ManeuverDirection` raw value, except for "none".
    static func laneIndication(_ value: NROLaneIndication, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .straight: return "straight"
            case .left_: return "left"
            case .right_: return "right"
            case .slightleft: return "slight left"
            case .slightright: return "slight right"
            case .sharpleft: return "sharp left"
            case .sharpright: return "sharp right"
            case .uturn: return "uturn"
            case .none_: return "none"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }

    static func designatedVehicleType(
        _ value: NROLaneDesignatedVehicleType,
        raw: () -> String?
    ) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .bicycle: return "bicycle"
            case .bus: return "bus"
            case .hov: return "hov"
            case .moped: return "moped"
            case .motorcycle: return "motorcycle"
            case .taxi: return "taxi"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }

    static func lanePaymentMethod(_ value: NROLanePaymentMethod, raw: () -> String?) -> String? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .general: return "general"
            case .etc: return "etc"
            case .etcx: return "etcx"
            case .cash: return "cash"
            case .exactcash: return "exact_cash"
            case .coins: return "coins"
            case .notes: return "notes"
            case .debitcards: return "debit_cards"
            case .passcard: return "pass_card"
            case .creditcards: return "credit_cards"
            case .video: return "video"
            case .cryptocurrencies: return "cryptocurrencies"
            case .app: return "app"
            case .etc2: return "etc2"
            default: return nil
            }
        case .unknown(let raw):
            return raw
        }
    }
}
#endif
