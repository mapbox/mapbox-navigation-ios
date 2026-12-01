#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case maneuverLocation = "maneuver.location"
    case weight
}

extension RouteStep {
    /// Only stored properties are read here; deferred fields are read from `buffer` on first access.
    ///
    /// - Parameter administrativeRegions: The leg's `admins`, or `nil` if the leg has none; only then does the JSON
    ///   path fill `Intersection.regionCode`.
    /// - Parameter legIndex: With `index` and the buffer, identifies the table.
    init(
        nro step: NROLegStep,
        buffer: NROBuffer,
        legIndex: Int,
        index: Int,
        administrativeRegions: [AdministrativeRegion]?,
        context: NROBuildContext
    ) throws {
        let unrecognized = step.unrecognizedProperties
        func rawString(_ key: CodingKeys) -> String? {
            FlexBuffers.string(forKey: key.stringValue, in: unrecognized)
        }

        let nroManeuver = try context.require(step.maneuver, CodingKeys.maneuver)
        let maneuverBytes = nroManeuver.unrecognizedProperties
        func rawManeuverString(_ key: Maneuver.CodingKeys) -> String? {
            FlexBuffers.string(forKey: key.stringValue, in: maneuverBytes)
        }
        let maneuverCoordinate = try context.require(nroManeuver.location, NROKey.maneuverLocation)
        let maneuverLocation = LocationCoordinate2D(
            latitude: maneuverCoordinate.latitude,
            longitude: maneuverCoordinate.longitude
        )
        // An unrecognized maneuver type reads as a turn, as in `Maneuver.init(from:)`.
        let maneuverType = nroManeuver.type.flatMap { value in
            NROEnums.maneuverType(value, raw: { rawManeuverString(.type) })
        } ?? .default
        let maneuverDirection = nroManeuver.modifier.map { value in
            NROEnums.maneuverDirection(value, raw: { rawManeuverString(.direction) })
                ?? .undefined
        }
        let instructions = nroManeuver.instruction
            ?? "\(maneuverType) \(maneuverDirection?.rawValue ?? "")"

        let drivingSide = try context.require(
            step.drivingSide.flatMap { value in
                NROEnums.drivingSide(value, raw: { rawString(.drivingSide) })
            },
            CodingKeys.drivingSide
        )

        let transportType = try context.require(
            NROEnums.transportType(step.mode, raw: { rawString(.transportType) }),
            CodingKeys.transportType
        )

        let signStandard: SignStandard? = if let value = step.speedLimitSign {
            try context.require(
                NROEnums.signStandard(value, raw: { rawString(.speedLimitSignStandard) }),
                CodingKeys.speedLimitSignStandard
            )
        } else {
            nil
        }
        let speedUnit: UnitSpeed? = if let value = step.speedLimitUnit {
            try context.require(
                NROEnums.speedUnit(value, raw: { rawString(.speedLimitUnit) }),
                CodingKeys.speedLimitUnit
            )
        } else {
            nil
        }

        self.init(
            deferred: .native(NativeRouteStep(
                step: step,
                buffer: buffer,
                legIndex: legIndex,
                index: index,
                administrativeRegions: administrativeRegions,
                drivingSide: drivingSide,
                isRound: maneuverType == .takeRotary || maneuverType == .takeRoundabout,
                context: context
            )),
            transportType: transportType,
            maneuverLocation: maneuverLocation,
            maneuverType: maneuverType,
            maneuverDirection: maneuverDirection,
            instructions: instructions,
            initialHeading: nroManeuver.bearingBefore,
            finalHeading: nroManeuver.bearingAfter,
            drivingSide: drivingSide,
            distance: step.distance,
            expectedTravelTime: step.duration,
            typicalTravelTime: step.durationTypical,
            speedLimitSignStandard: signStandard,
            speedLimitUnit: speedUnit
        )
        self.exitIndex = nroManeuver.exit.map(Int.init)
    }

    // MARK: Deferred fields

    static func nroSpokenInstructions(
        _ step: NROLegStep,
        context: NROBuildContext
    ) throws -> [SpokenInstruction]? {
        guard step.hasVoiceInstructions else { return nil }
        return try context.array(count: step.voiceInstructionsCount) { index in
            try step.voiceInstructions(at: index).map { try SpokenInstruction(nro: $0, context: context) }
        }
    }

    static func nroVisualInstructions(
        _ step: NROLegStep,
        drivingSide: DrivingSide,
        context: NROBuildContext
    ) throws -> [VisualInstructionBanner]? {
        guard step.hasBannerInstructions else { return nil }
        return try context.array(count: step.bannerInstructionsCount) { index in
            try step.bannerInstructions(at: index).map {
                try VisualInstructionBanner(nro: $0, drivingSide: drivingSide, context: context)
            }
        }
    }

    /// The fields that the JSON path decodes from one `intersections` array.
    struct NROIntersections {
        var intersections: [Intersection]?
        var administrativeAreaContainerByIntersection: [Int?]?
        var segmentIndicesByIntersection: [Int?]?
    }

    static func nroIntersections(
        _ step: NROLegStep,
        administrativeRegions: [AdministrativeRegion]?,
        context: NROBuildContext
    ) throws -> NROIntersections {
        guard step.hasIntersections else { return NROIntersections() }
        var built: [Intersection] = []
        var admins: [Int?] = []
        var geometries: [Int?] = []
        let count = step.intersectionsCount
        built.reserveCapacity(Int(count))
        admins.reserveCapacity(Int(count))
        geometries.reserveCapacity(Int(count))
        for index in 0..<count {
            guard let nroIntersection = step.intersections(at: index) else { continue }
            var intersection = try Intersection(nro: nroIntersection, context: context)
            let adminIndex = nroIntersection.adminIndex.map(Int.init)
            // `Intersection.regionCode` is not part of the response: the leg's admins resolve it.
            if let administrativeRegions, let adminIndex, administrativeRegions.indices.contains(adminIndex) {
                intersection.updateRegionCode(administrativeRegions[adminIndex].countryCode)
            }
            built.append(intersection)
            admins.append(adminIndex)
            geometries.append(nroIntersection.geometryIndex.map(Int.init))
        }
        return NROIntersections(
            intersections: built,
            administrativeAreaContainerByIntersection: admins,
            segmentIndicesByIntersection: geometries
        )
    }

    /// The fields that the JSON path decodes through `Road`.
    struct NRORoad {
        var exitCodes: [String]?
        var exitNames: [String]?
        var phoneticExitNames: [String]?
        var names: [String]?
        var phoneticNames: [String]?
        var codes: [String]?
        var destinationCodes: [String]?
        var destinations: [String]?
    }

    static func nroRoad(_ step: NROLegStep, isRound: Bool) -> NRORoad {
        let road = Road(
            name: step.name ?? "",
            ref: step.ref,
            exits: step.exits,
            destination: step.destinations,
            rotaryName: step.rotaryName
        )
        if isRound {
            return NRORoad(
                exitCodes: road.exitCodes,
                exitNames: road.names,
                phoneticExitNames: step.pronunciation?.tagValues(separatedBy: ";"),
                names: road.rotaryNames,
                phoneticNames: step.rotaryPronunciation?.tagValues(separatedBy: ";"),
                codes: road.codes,
                destinationCodes: road.destinationCodes,
                destinations: road.destinations
            )
        }
        return NRORoad(
            exitCodes: road.exitCodes,
            exitNames: nil,
            phoneticExitNames: nil,
            names: road.names,
            phoneticNames: step.pronunciation?.tagValues(separatedBy: ";"),
            codes: road.codes,
            destinationCodes: road.destinationCodes,
            destinations: road.destinations
        )
    }

    static func nroShape(_ step: NROLegStep, context: NROBuildContext) -> LineString? {
        context.lineString(
            count: step.geometryNumericCount,
            stringIsPresent: step.geometry != nil,
            at: { step.geometryNumeric(at: $0) }
        )
    }

    /// Must stay equal to `nroShape(...)?.coordinates.count`, which `context.lineString` decides: no coordinates
    /// read as an empty line only when the polyline string is present, and a lone coordinate is doubled unless
    /// the shape format is GeoJSON.
    static func nroShapeCoordinateCount(_ step: NROLegStep, context: NROBuildContext) -> Int? {
        let count = Int(step.geometryNumericCount)
        if count == 0 {
            return step.geometry != nil ? 0 : nil
        }
        if count == 1, context.options.shapeFormat != .geoJSON {
            return 2
        }
        return count
    }

    static func nroForeignMembers(_ step: NROLegStep, context: NROBuildContext) -> JSONObject {
        context.foreignMembers(
            step.unrecognizedProperties,
            adding: unmodeledMembers(of: step)
        )
    }

    static func nroManeuverForeignMembers(
        _ step: NROLegStep,
        context: NROBuildContext
    ) -> JSONObject {
        guard let maneuver = step.maneuver else { return [:] }
        return context.foreignMembers(
            maneuver.unrecognizedProperties,
            excluding: Maneuver.CodingKeys.self
        )
    }

    /// `weight` defaults to 1 in the buffer, so an absent value is indistinguishable from an explicit 1.
    private static func unmodeledMembers(of step: NROLegStep) -> JSONObject {
        var members = JSONObject()
        if step.weight != 1.0 {
            members[NROKey.weight.stringValue] = JSONValue.number(step.weight)
        }
        return members
    }
}

extension NROEnums {
    static func maneuverType(_ value: NROManeuverType, raw: () -> String?) -> ManeuverType? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .turn: return .turn
            case .newname: return .passNameChange
            case .depart: return .depart
            case .arrive: return .arrive
            case .merge: return .merge
            case .onramp: return .takeOnRamp
            case .offramp: return .takeOffRamp
            case .fork: return .reachFork
            case .endofroad: return .reachEnd
            case .continue_: return .continue
            case .roundabout: return .takeRoundabout
            case .rotary: return .takeRotary
            case .roundaboutturn: return .turnAtRoundabout
            case .notification: return .heedWarning
            case .exitroundabout: return .exitRoundabout
            case .exitrotary: return .exitRotary
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { ManeuverType(rawValue: $0) }
        }
    }

    static func maneuverDirection(
        _ value: NROManeuverModifier,
        raw: () -> String?
    ) -> ManeuverDirection? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .uturn: return .uTurn
            case .sharpright: return .sharpRight
            case .right_: return .right
            case .slightright: return .slightRight
            case .straight: return .straightAhead
            case .slightleft: return .slightLeft
            case .left_: return .left
            case .sharpleft: return .sharpLeft
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { ManeuverDirection(rawValue: $0) }
        }
    }

    static func drivingSide(_ value: NRODrivingSide, raw: () -> String?) -> DrivingSide? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .left_: return .left
            case .right_: return .right
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { DrivingSide(rawValue: $0) }
        }
    }

    static func transportType(_ value: NROTransportMode, raw: () -> String?) -> TransportType? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .driving: return .automobile
            case .walking: return .walking
            case .cycling: return .cycling
            case .ferry: return .ferry
            case .train: return .train
            case .unaccessible: return .inaccessible
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap(TransportType.init(directionsValue:))
        }
    }

    static func signStandard(_ value: NROSpeedLimitSign, raw: () -> String?) -> SignStandard? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .mutcd: return .mutcd
            case .vienna: return .viennaConvention
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { SignStandard(rawValue: $0) }
        }
    }

    static func speedUnit(_ value: NROSpeedLimitUnit, raw: () -> String?) -> UnitSpeed? {
        switch NROReading.enumValue(value, unknownCase: .unknown, raw: raw()) {
        case .known(let known):
            switch known {
            case .kmph: return .kilometersPerHour
            case .mph: return .milesPerHour
            default: return nil
            }
        case .unknown(let raw):
            return raw.flatMap { SpeedLimitDescriptor.UnitDescriptor(rawValue: $0)?.describedUnit }
        }
    }
}
#endif
