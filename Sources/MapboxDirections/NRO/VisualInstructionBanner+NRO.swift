#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension VisualInstructionBanner {
    /// - Parameter drivingSide: The step's driving side; `RouteStep` overwrites the banner's own with it.
    init(
        nro banner: NROBannerInstructions,
        drivingSide: DrivingSide,
        context: NROBuildContext
    ) throws {
        try self.init(
            distanceAlongStep: banner.distanceAlongGeometry,
            primary: VisualInstruction(
                nro: context.require(banner.primary, CodingKeys.primaryInstruction),
                context: context
            ),
            secondary: banner.secondary.map { try VisualInstruction(nro: $0, context: context) },
            tertiary: banner.sub.map { try VisualInstruction(nro: $0, context: context) },
            quaternary: banner.view.map { try VisualInstruction(nro: $0, context: context) },
            drivingSide: drivingSide
        )
        self.foreignMembers = context.foreignMembers(
            banner.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }
}
#endif
