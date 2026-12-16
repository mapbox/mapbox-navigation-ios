import CarPlay
import CoreLocation
import MapboxDirections
@testable import MapboxNavigationCore
@testable import MapboxNavigationUIKit
import TestHelper
import XCTest

/// Left-hand maneuver symbols are produced by drawing the right-hand glyph and mirroring it. The mirroring has to
/// end up in the pixel data, because CarPlay on some iOS versions may render `CPImageSet` contents without honoring
/// `UIImage.imageOrientation`, causing arrows to point the wrong way.
///
/// These tests read raw `CGImage` pixels rather than wrapping images in `UIImageView`, which applies
/// `imageOrientation` and would hide the defect.
final class ManeuverImageOrientationTests: TestCase {
    private let imageSize = CGSize(width: 30, height: 30)

    // MARK: Mirrored maneuvers

    func testTurnLeftMirrorsTurnRight() throws {
        try assertMirrorsReference(
            instruction(.turn, .left),
            reference: instruction(.turn, .right)
        )
    }

    func testSlightLeftMirrorsSlightRight() throws {
        try assertMirrorsReference(
            instruction(.turn, .slightLeft),
            reference: instruction(.turn, .slightRight)
        )
    }

    func testSharpLeftMirrorsSharpRight() throws {
        try assertMirrorsReference(
            instruction(.turn, .sharpLeft),
            reference: instruction(.turn, .sharpRight)
        )
    }

    func testMergeLeftMirrorsMergeRight() throws {
        try assertMirrorsReference(
            instruction(.merge, .left),
            reference: instruction(.merge, .right)
        )
    }

    func testOffRampLeftMirrorsOffRampRight() throws {
        try assertMirrorsReference(
            instruction(.takeOffRamp, .left),
            reference: instruction(.takeOffRamp, .right)
        )
    }

    func testForkLeftMirrorsForkRight() throws {
        try assertMirrorsReference(
            instruction(.reachFork, .left),
            reference: instruction(.reachFork, .right)
        )
    }

    func testArriveLeftMirrorsArriveRight() throws {
        try assertMirrorsReference(
            instruction(.arrive, .left),
            reference: instruction(.arrive, .right)
        )
    }

    func testUTurnMirrorsOnRightHandTraffic() throws {
        try assertMirrorsReference(
            instruction(.turn, .uTurn),
            drivingSide: .right,
            reference: instruction(.turn, .uTurn),
            referenceDrivingSide: .left
        )
    }

    func testRoundaboutMirrorsOnLeftHandTraffic() throws {
        try assertMirrorsReference(
            instruction(.takeRoundabout, .left, degrees: 270),
            drivingSide: .left,
            reference: instruction(.takeRoundabout, .left, degrees: 270),
            referenceDrivingSide: .right
        )
    }

    func testRotaryMirrorsOnLeftHandTraffic() throws {
        try assertMirrorsReference(
            instruction(.takeRotary, .left, degrees: 270),
            drivingSide: .left,
            reference: instruction(.takeRotary, .left, degrees: 270),
            referenceDrivingSide: .right
        )
    }

    // MARK: Non-mirrored maneuvers

    func testNonMirroredManeuversUseUpOrientation() throws {
        let instructions = [
            instruction(.turn, .right),
            instruction(.turn, .slightRight),
            instruction(.turn, .sharpRight),
            instruction(.turn, .straightAhead),
            instruction(.merge, .right),
            instruction(.arrive, .right),
            instruction(.arrive, nil),
        ]

        for instruction in instructions {
            let image = try XCTUnwrap(maneuverImage(for: instruction, drivingSide: .right))
            XCTAssertEqual(
                image.imageOrientation,
                .up,
                "\(instruction.maneuverType?.rawValue ?? "turn")/" +
                    "\(instruction.maneuverDirection?.rawValue ?? "none") should not be mirrored."
            )
        }
    }

    // MARK: CarPlay image set

    func testMirroredManeuverBakesFlipIntoDrawWithoutViewTransform() throws {
        let view = ManeuverView(frame: CGRect(origin: .zero, size: imageSize))
        view.backgroundColor = .clear
        view.visualInstruction = instruction(.turn, .left)
        view.drivingSide = .right

        let image = try XCTUnwrap(view.imageRepresentation)
        XCTAssertEqual(
            view.transform,
            .identity,
            "Mirroring belongs in the drawing context so layer snapshots and CarPlay images match without a second blit."
        )
        XCTAssertEqual(image.imageOrientation, .up)

        let rightView = ManeuverView(frame: CGRect(origin: .zero, size: imageSize))
        rightView.backgroundColor = .clear
        rightView.visualInstruction = instruction(.turn, .right)
        let rightImage = try XCTUnwrap(rightView.imageRepresentation)

        let leftPixels = try pixels(of: image)
        let rightPixels = try pixels(of: rightImage)
        assertPixelsMatch(leftPixels.bytes, rightPixels.horizontallyMirrored())
    }

    func testManeuverSymbolImagePixelsFollowTheRequestedAppearance() throws {
        let turn = instruction(.turn, .right)
        let light = try XCTUnwrap(turn.maneuverSymbolImage(
            side: .right,
            visualInstruction: turn,
            traits: carPlayTraits(.light)
        ))
        let dark = try XCTUnwrap(turn.maneuverSymbolImage(
            side: .right,
            visualInstruction: turn,
            traits: carPlayTraits(.dark)
        ))

        let lightInk = try meanInkLuminance(of: light)
        let darkInk = try meanInkLuminance(of: dark)
        XCTAssertGreaterThan(
            darkInk,
            lightInk + 0.25,
            "Dark appearance should paint UIColor.label as light ink, and light appearance should paint it dark."
        )
    }

    func testInstructionTextBakesLabelColorForTheRequestedAppearance() throws {
        let instruction = VisualInstruction(
            text: "Main Street",
            maneuverType: .turn,
            maneuverDirection: .right,
            components: [
                .text(text: .init(text: "Main Street", abbreviation: nil, abbreviationPriority: nil)),
            ]
        )
        let bounds = { CGRect(x: 0, y: 0, width: 200, height: 30) }
        let light = try XCTUnwrap(instruction.carPlayManeuverLabelAttributedText(
            bounds: bounds,
            shieldHeight: 16,
            window: nil,
            traitCollection: carPlayTraits(.light),
            instructionLabelType: PrimaryLabel.self
        ))
        let dark = try XCTUnwrap(instruction.carPlayManeuverLabelAttributedText(
            bounds: bounds,
            shieldHeight: 16,
            window: nil,
            traitCollection: carPlayTraits(.dark),
            instructionLabelType: PrimaryLabel.self
        ))

        let lightInk = try inkLuminance(foregroundColorIn: light)
        let darkInk = try inkLuminance(foregroundColorIn: dark)
        XCTAssertGreaterThan(
            darkInk,
            lightInk + 0.25,
            "Instruction text has to be resolved for the appearance CarPlay is showing when the string is created."
        )
    }

    @MainActor
    func testInstructionTextKeepsAppearanceTextColor() throws {
        let customColor = UIColor.systemRed
        PrimaryLabel.appearance(whenContainedInInstancesOf: [AppearanceTestWindow.self]).normalTextColor = customColor
        let window = AppearanceTestWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        let instruction = VisualInstruction(
            text: "Main Street",
            maneuverType: .turn,
            maneuverDirection: .right,
            components: [
                .text(text: .init(text: "Main Street", abbreviation: nil, abbreviationPriority: nil)),
            ]
        )

        for style in [UIUserInterfaceStyle.light, .dark] {
            let text = try XCTUnwrap(instruction.carPlayManeuverLabelAttributedText(
                bounds: { CGRect(x: 0, y: 0, width: 200, height: 30) },
                shieldHeight: 16,
                window: window,
                traitCollection: carPlayTraits(style),
                instructionLabelType: PrimaryLabel.self
            ))
            let foreground = try XCTUnwrap(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
            XCTAssertEqual(
                rgba(of: foreground),
                rgba(of: customColor.resolvedColor(with: carPlayTraits(style))),
                "A PrimaryLabel appearance color has to survive, resolved for the requested appearance."
            )
        }
    }

    /// `.black` is also `StylableLabel`'s default, so an explicitly configured black must not be mistaken for
    /// "no appearance was applied" and replaced with the semantic `UIColor.label`, which is white in Dark.
    @MainActor
    func testInstructionTextKeepsExplicitBlackAppearanceTextColor() throws {
        PrimaryLabel.appearance(whenContainedInInstancesOf: [BlackAppearanceTestWindow.self]).normalTextColor = .black
        let window = BlackAppearanceTestWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))

        for style in [UIUserInterfaceStyle.light, .dark] {
            let foreground = try textColor(
                of: PrimaryLabel.self,
                window: window,
                traits: carPlayTraits(style)
            )
            XCTAssertEqual(
                rgba(of: foreground),
                rgba(of: UIColor.black.resolvedColor(with: carPlayTraits(style))),
                "An explicitly configured black has to survive in \(style == .dark ? "Dark" : "Light") appearance."
            )
        }
    }

    /// Without any appearance customization the semantic defaults apply.
    ///
    /// This deliberately passes no window: `UIAppearance` proxies can't be removed once registered, and
    /// `testInstructionTextKeepsGlobalAppearanceTextColorOnCarPlay` registers a global `PrimaryLabel` one.
    @MainActor
    func testInstructionTextUsesSemanticDefaultsWithoutAppearanceCustomization() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = carPlayTraits(style)
            let primary = try textColor(of: PrimaryLabel.self, window: nil, traits: traits)
            XCTAssertEqual(
                rgba(of: primary),
                rgba(of: UIColor.label.resolvedColor(with: traits)),
                "PrimaryLabel should default to UIColor.label."
            )
            let secondary = try textColor(of: SecondaryLabel.self, window: nil, traits: traits)
            XCTAssertEqual(
                rgba(of: secondary),
                rgba(of: UIColor.secondaryLabel.resolvedColor(with: traits)),
                "SecondaryLabel should default to UIColor.secondaryLabel."
            )
        }
    }

    /// `DayStyle.applyCarPlayStyling()` registers an idiom-specific `PrimaryLabel`/`SecondaryLabel` appearance
    /// proxy for fonts. That proxy outranks a customer's own, less-specific `PrimaryLabel.appearance()` color by
    /// `UIAppearance` specificity rules, so it must never also set `normalTextColor`, or it would silently
    /// discard a global customer customization (unlike the `whenContainedInInstancesOf` case covered above).
    @MainActor
    func testInstructionTextKeepsGlobalAppearanceTextColorOnCarPlay() throws {
        let customColor = UIColor.systemRed
        PrimaryLabel.appearance().normalTextColor = customColor
        defer { PrimaryLabel.appearance().normalTextColor = .black }

        let style = DayStyle()
        style.traitCollection = UITraitCollection(userInterfaceIdiom: .carPlay)
        style.apply()

        let window = CarPlayAppearanceTestWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        let instruction = VisualInstruction(
            text: "Main Street",
            maneuverType: .turn,
            maneuverDirection: .right,
            components: [
                .text(text: .init(text: "Main Street", abbreviation: nil, abbreviationPriority: nil)),
            ]
        )

        for style in [UIUserInterfaceStyle.light, .dark] {
            let text = try XCTUnwrap(instruction.carPlayManeuverLabelAttributedText(
                bounds: { CGRect(x: 0, y: 0, width: 200, height: 30) },
                shieldHeight: 16,
                window: window,
                traitCollection: carPlayTraits(style),
                instructionLabelType: PrimaryLabel.self
            ))
            let foreground = try XCTUnwrap(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
            XCTAssertEqual(
                rgba(of: foreground),
                rgba(of: customColor.resolvedColor(with: carPlayTraits(style))),
                "A global PrimaryLabel appearance color has to survive CarPlay-idiom styling, resolved for the requested appearance."
            )
        }
    }

    @MainActor
    func testLanesUseLaneViewAppearanceColors() throws {
        let darkTraits = carPlayTraits(.dark)
        let laneAppearance = MapboxNavigationUIKit.LaneView.appearance(for: darkTraits)
        laneAppearance.primaryColor = .systemRed
        laneAppearance.secondaryColor = .systemRed
        defer { DayStyle().applyCarPlayManeuversStyling(for: darkTraits) }

        let lanes = VisualInstruction(
            text: "",
            maneuverType: .turn,
            maneuverDirection: .straightAhead,
            components: [
                .lane(indications: .straightAhead, isUsable: true, preferredDirection: nil),
                .lane(indications: .left, isUsable: false, preferredDirection: nil),
            ]
        )

        let symbol = try XCTUnwrap(lanes.lanesSymbolImage(
            side: .right,
            direction: .straightAhead,
            scale: 2,
            traits: darkTraits
        ))
        try assertInkIsRed(symbol)

        // `CPImageSet` shows `lightContentImage` on a dark background, so it carries the dark appearance colors.
        let imageSet = try XCTUnwrap(lanes.lanesImageSet(side: .right, direction: .straightAhead, scale: 2))
        try assertInkIsRed(imageSet.lightContentImage)
    }

    func testCarPlayImageSetBakesMirrorIntoBothVariants() throws {
        let leftInstruction = instruction(.turn, .left)
        let rightInstruction = instruction(.turn, .right)

        let leftImageSet = try XCTUnwrap(leftInstruction.maneuverImageSet(
            side: .right,
            visualInstruction: leftInstruction
        ))
        let rightImageSet = try XCTUnwrap(rightInstruction.maneuverImageSet(
            side: .right,
            visualInstruction: rightInstruction
        ))

        for (left, right) in [
            (leftImageSet.lightContentImage, rightImageSet.lightContentImage),
            (leftImageSet.darkContentImage, rightImageSet.darkContentImage),
        ] {
            XCTAssertEqual(left.imageOrientation, .up)
            XCTAssertEqual(right.imageOrientation, .up)

            let leftPixels = try pixels(of: left)
            let rightPixels = try pixels(of: right)
            assertPixelsMatch(leftPixels.bytes, rightPixels.horizontallyMirrored())
        }
    }

    // MARK: Helpers

    /// Generic so the label under test is exactly `T`; an existential `InstructionLabel.Type` would make the
    /// generic parameter `InstructionLabel` itself and skip `PrimaryLabel`/`SecondaryLabel` styling.
    private func textColor(
        of labelType: (some InstructionLabel).Type,
        window: UIWindow?,
        traits: UITraitCollection,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> UIColor {
        let instruction = VisualInstruction(
            text: "Main Street",
            maneuverType: .turn,
            maneuverDirection: .right,
            components: [
                .text(text: .init(text: "Main Street", abbreviation: nil, abbreviationPriority: nil)),
            ]
        )
        let text = try XCTUnwrap(
            instruction.carPlayManeuverLabelAttributedText(
                bounds: { CGRect(x: 0, y: 0, width: 200, height: 30) },
                shieldHeight: 16,
                window: window,
                traitCollection: traits,
                instructionLabelType: labelType
            ),
            file: file,
            line: line
        )
        return try XCTUnwrap(
            text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor,
            file: file,
            line: line
        )
    }

    private func assertMirrorsReference(
        _ instruction: VisualInstruction,
        drivingSide: DrivingSide = .right,
        reference: VisualInstruction,
        referenceDrivingSide: DrivingSide = .right,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let mirroredImage = try XCTUnwrap(
            maneuverImage(for: instruction, drivingSide: drivingSide),
            file: file,
            line: line
        )
        let referenceImage = try XCTUnwrap(
            maneuverImage(for: reference, drivingSide: referenceDrivingSide),
            file: file,
            line: line
        )

        XCTAssertEqual(
            mirroredImage.imageOrientation,
            .up,
            "The mirror must live in the pixel data, not in orientation metadata.",
            file: file,
            line: line
        )
        XCTAssertEqual(referenceImage.imageOrientation, .up, file: file, line: line)

        let mirroredPixels = try pixels(of: mirroredImage, file: file, line: line)
        let referencePixels = try pixels(of: referenceImage, file: file, line: line)

        XCTAssertNotEqual(
            referencePixels.bytes,
            referencePixels.horizontallyMirrored(),
            "The reference glyph is symmetric, so this comparison cannot detect a missing mirror.",
            file: file,
            line: line
        )
        assertPixelsMatch(
            mirroredPixels.bytes,
            referencePixels.horizontallyMirrored(),
            file: file,
            line: line
        )
    }

    private func assertPixelsMatch(
        _ lhs: [UInt8],
        _ rhs: [UInt8],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard lhs.count == rhs.count else {
            return XCTFail("Images differ in size: \(lhs.count) vs \(rhs.count) bytes.", file: file, line: line)
        }

        let differences = zip(lhs, rhs).map { abs(Int($0) - Int($1)) }
        let mean = Double(differences.reduce(0, +)) / Double(differences.count)
        XCTAssertLessThanOrEqual(
            mean,
            1,
            "Mean channel difference \(mean) (max \(differences.max() ?? 0)) is too large to be a mirrored render.",
            file: file,
            line: line
        )
    }

    private func carPlayTraits(_ style: UIUserInterfaceStyle) -> UITraitCollection {
        UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceIdiom: .carPlay),
            UITraitCollection(userInterfaceStyle: style),
        ])
    }

    private func rgba(of color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha]
    }

    private func assertInkIsRed(_ image: UIImage, file: StaticString = #filePath, line: UInt = #line) throws {
        let bitmap = try pixels(of: image, file: file, line: line)
        var red = 0.0
        var green = 0.0
        var count = 0
        var index = 0
        while index + 3 < bitmap.bytes.count {
            let alpha = Double(bitmap.bytes[index + 3]) / 255
            if alpha > 0.2 {
                red += Double(bitmap.bytes[index]) / 255 / alpha
                green += Double(bitmap.bytes[index + 1]) / 255 / alpha
                count += 1
            }
            index += 4
        }
        XCTAssertGreaterThan(count, 0, "The lanes image has no ink.", file: file, line: line)
        XCTAssertGreaterThan(
            red / Double(max(count, 1)),
            green / Double(max(count, 1)) + 0.4,
            "Lanes should be painted with the LaneView appearance color, not UIColor.label.",
            file: file,
            line: line
        )
    }

    private func inkLuminance(
        foregroundColorIn text: NSAttributedString,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> Double {
        let color = try XCTUnwrap(
            text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor,
            file: file,
            line: line
        )
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        XCTAssertTrue(
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha),
            "Foreground color must already be resolved. CarPlay does not re-resolve a dynamic color later.",
            file: file,
            line: line
        )
        return (0.2126 * Double(red)) + (0.7152 * Double(green)) + (0.0722 * Double(blue))
    }

    private func maneuverImage(for instruction: VisualInstruction, drivingSide: DrivingSide) -> UIImage? {
        instruction.maneuverViewImage(
            drivingSide: drivingSide,
            visualInstruction: instruction,
            color: .black,
            size: imageSize
        )
    }

    private func instruction(
        _ maneuverType: ManeuverType?,
        _ maneuverDirection: ManeuverDirection?,
        degrees: CLLocationDegrees = 180
    ) -> VisualInstruction {
        VisualInstruction(
            text: "",
            maneuverType: maneuverType,
            maneuverDirection: maneuverDirection,
            components: [.delimiter(text: .init(text: "", abbreviation: nil, abbreviationPriority: nil))],
            degrees: degrees
        )
    }

    /// Reads the pixels backing the image while ignoring `imageOrientation`, matching the affected CarPlay behavior.
    private func pixels(
        of image: UIImage,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> Bitmap {
        let cgImage = try XCTUnwrap(image.cgImage, file: file, line: line)
        let width = cgImage.width
        let height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)

        let didDraw = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }

            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        XCTAssertTrue(didDraw, "Could not read pixels of the maneuver image.", file: file, line: line)
        XCTAssertTrue(bytes.contains { $0 != 0 }, "The maneuver image is blank.", file: file, line: line)

        return Bitmap(bytes: bytes, width: width, height: height)
    }

    /// Average luminance of pixels that are actually painted, ignoring the clear background.
    private func meanInkLuminance(
        of image: UIImage,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> Double {
        let bitmap = try pixels(of: image, file: file, line: line)
        var luminanceSum = 0.0
        var count = 0
        var index = 0
        while index + 3 < bitmap.bytes.count {
            let alpha = Double(bitmap.bytes[index + 3]) / 255
            if alpha > 0.2 {
                let red = Double(bitmap.bytes[index]) / 255
                let green = Double(bitmap.bytes[index + 1]) / 255
                let blue = Double(bitmap.bytes[index + 2]) / 255
                luminanceSum += (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
                count += 1
            }
            index += 4
        }
        XCTAssertGreaterThan(count, 0, "The maneuver image has no ink.", file: file, line: line)
        return luminanceSum / Double(max(count, 1))
    }

    /// Scopes `UIAppearance` overrides to these tests.
    private final class AppearanceTestWindow: UIWindow {}

    /// Separate from `AppearanceTestWindow` so a black proxy can't leak into other tests.
    private final class BlackAppearanceTestWindow: UIWindow {}

    /// Reports the `.carPlay` idiom so `UIAppearance` matches CarPlay-idiom-specific proxies, the way the real
    /// CarPlay window does, instead of whatever idiom the test host happens to run under.
    private final class CarPlayAppearanceTestWindow: UIWindow {
        override var traitCollection: UITraitCollection {
            UITraitCollection(userInterfaceIdiom: .carPlay)
        }
    }

    private struct Bitmap {
        let bytes: [UInt8]
        let width: Int
        let height: Int

        func horizontallyMirrored() -> [UInt8] {
            let bytesPerPixel = 4
            let bytesPerRow = width * bytesPerPixel
            var mirrored = bytes

            for y in 0..<height {
                for x in 0..<width {
                    let source = y * bytesPerRow + x * bytesPerPixel
                    let destination = y * bytesPerRow + (width - 1 - x) * bytesPerPixel
                    for component in 0..<bytesPerPixel {
                        mirrored[destination + component] = bytes[source + component]
                    }
                }
            }

            return mirrored
        }
    }
}
