#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension VisualInstruction.Component {
    init(nro component: NROBannerComponents, context: NROBuildContext) throws {
        let bytes = component.unrecognizedProperties
        let kind = NROEnums.componentKind(
            component.type,
            raw: { FlexBuffers.string(forKey: CodingKeys.kind.stringValue, in: bytes) }
        )

        if kind == .lane {
            let directions: [String] = context.array(count: component.directionsCount) { component.directions(at: $0) }
            guard let indications = LaneIndication(descriptions: directions) else {
                throw NROBuildError.invalidValue(field: CodingKeys.directions, value: directions.joined(separator: ","))
            }
            let isUsable = try context.require(component.active, CodingKeys.isActive)
            let preferredDirection = component.activeDirection.map { ManeuverDirection(rawValue: $0) ?? .undefined }
            self = .lane(indications: indications, isUsable: isUsable, preferredDirection: preferredDirection)
            return
        }

        let text = try TextRepresentation(
            text: context.require(component.text, CodingKeys.text),
            abbreviation: component.abbreviation,
            abbreviationPriority: component.abbreviationPriority.map(Int.init)
        )

        switch kind {
        case .delimiter:
            self = .delimiter(text: text)
        case .text:
            self = .text(text: text)
        case .image:
            let imageBaseURL = component.imageBaseUrl.flatMap { URL(string: $0) }
            let shield = try component.mapboxShield.map { try ShieldRepresentation(nro: $0, context: context) }
            self = .image(image: ImageRepresentation(imageBaseURL: imageBaseURL, shield: shield), alternativeText: text)
        case .exit:
            self = .exit(text: text)
        case .exitCode:
            self = .exitCode(text: text)
        case .guidanceView:
            let imageURL = component.imageUrl.flatMap { URL(string: $0) }
            self = .guidanceView(image: GuidanceViewImageRepresentation(imageURL: imageURL), alternativeText: text)
        case .lane:
            preconditionFailure("Lane components are built above.")
        }
    }
}

extension VisualInstruction.Component.ShieldRepresentation {
    init(nro shield: NROMapboxShield, context: NROBuildContext) throws {
        let baseURL = try context.require(shield.baseUrl, CodingKeys.baseURL)
        guard let url = URL(string: baseURL) else {
            throw NROBuildError.invalidValue(field: CodingKeys.baseURL, value: baseURL)
        }
        try self.init(
            baseURL: url,
            name: context.require(shield.name, CodingKeys.name),
            textColor: context.require(shield.textColor, CodingKeys.textColor),
            text: context.require(shield.displayRef, CodingKeys.text)
        )
    }
}

extension NROEnums {
    /// A kind the JSON path does not recognize decodes as `.text`.
    static func componentKind(
        _ value: NROBannerComponentType,
        raw: () -> String?
    ) -> VisualInstruction.Component.Kind {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .text: return .text
            case .icon: return .image
            case .delimiter: return .delimiter
            case .exitnumber: return .exitCode
            case .exit: return .exit
            case .lane: return .lane
            case .guidanceview: return .guidanceView
            default: return .text
            }
        case .unknown(let raw):
            return raw.flatMap { VisualInstruction.Component.Kind(rawValue: $0) } ?? .text
        }
    }
}
#endif
