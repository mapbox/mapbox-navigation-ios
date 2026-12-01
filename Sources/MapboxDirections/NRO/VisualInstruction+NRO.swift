#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case drivingSide = "driving_side"
}

extension VisualInstruction {
    init(nro text: NROBannerText, context: NROBuildContext) throws {
        let bytes = text.unrecognizedProperties
        let components: [Component] = try context.array(count: text.componentsCount) { index in
            try text.components(at: index).map { try Component(nro: $0, context: context) }
        }
        try self.init(
            text: text.text,
            maneuverType: Self.maneuverType(text.type, bytes: bytes),
            maneuverDirection: Self.maneuverDirection(text.modifier, bytes: bytes),
            components: components,
            degrees: text.degrees
        )
        self.foreignMembers = context.foreignMembers(
            bytes,
            excluding: CodingKeys.self,
            adding: Self.unmodeledMembers(of: text)
        )
    }

    /// `BannerView` is `BannerText` without `degrees` and `driving_side`.
    init(nro view: NROBannerView, context: NROBuildContext) throws {
        let bytes = view.unrecognizedProperties
        let components: [Component] = try context.array(count: view.componentsCount) { index in
            try view.components(at: index).map { try Component(nro: $0, context: context) }
        }
        try self.init(
            text: view.text,
            maneuverType: Self.maneuverType(view.type, bytes: bytes),
            maneuverDirection: Self.maneuverDirection(view.modifier, bytes: bytes),
            components: components,
            degrees: nil
        )
        self.foreignMembers = context.foreignMembers(
            bytes,
            excluding: CodingKeys.self
        )
    }

    /// An unrecognized type makes the `ManeuverType` decoding throw here, unlike for `RouteStep` maneuvers.
    private static func maneuverType(
        _ value: NROManeuverType?,
        bytes: [UInt8]
    ) throws -> ManeuverType? {
        guard let value else { return nil }
        let key = CodingKeys.maneuverType
        guard let type = NROEnums.maneuverType(value, raw: { FlexBuffers.string(forKey: key.stringValue, in: bytes) })
        else {
            throw NROBuildError.invalidValue(field: key, value: FlexBuffers.string(forKey: key.stringValue, in: bytes))
        }
        return type
    }

    private static func maneuverDirection(
        _ value: NROManeuverModifier?,
        bytes: [UInt8]
    ) -> ManeuverDirection? {
        value.map { value in
            NROEnums.maneuverDirection(
                value,
                raw: { FlexBuffers.string(forKey: CodingKeys.maneuverDirection.stringValue, in: bytes) }
            )
                ?? .undefined
        }
    }

    /// `driving_side` is typed in the schema but unknown to `VisualInstruction`.
    private static func unmodeledMembers(of text: NROBannerText) -> JSONObject {
        var members = JSONObject()
        if let value = text.drivingSide,
           let side = NROEnums.drivingSide(
               value,
               raw: { FlexBuffers.string(forKey: NROKey.drivingSide.stringValue, in: text.unrecognizedProperties) }
           )
        {
            members[NROKey.drivingSide.stringValue] = JSONValue.string(side.rawValue)
        }
        return members
    }
}
#endif
