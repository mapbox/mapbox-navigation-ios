#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

extension SpokenInstruction {
    init(nro instruction: NROVoiceInstructions, context: NROBuildContext) throws {
        try self.init(
            distanceAlongStep: context.require(instruction.distanceAlongGeometry, CodingKeys.distanceAlongStep),
            text: context.require(instruction.announcement, CodingKeys.text),
            ssmlText: context.require(instruction.ssmlAnnouncement, CodingKeys.ssmlText)
        )
        self.foreignMembers = context.foreignMembers(
            instruction.unrecognizedProperties,
            excluding: CodingKeys.self
        )
    }
}
#endif
