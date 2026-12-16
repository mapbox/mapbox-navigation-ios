import CarPlay
import MapboxDirections

extension VisualInstruction {
    var laneComponents: [Component] {
        return components.filter { component -> Bool in
            if case .lane(indications: _, isUsable: _, preferredDirection: _) = component {
                return true
            }

            return false
        }
    }

    var containsLaneIndications: Bool {
        return laneComponents.count > 0
    }

    func maneuverViewImage(
        drivingSide: DrivingSide,
        visualInstruction: VisualInstruction?,
        color: UIColor,
        secondaryColor: UIColor = .defaultTurnArrowSecondary,
        size: CGSize
    ) -> UIImage? {
        let maneuverView = ManeuverView()
        maneuverView.frame = CGRect(origin: .zero, size: size)
        maneuverView.primaryColor = color
        maneuverView.secondaryColor = secondaryColor
        maneuverView.backgroundColor = .clear
        maneuverView.scale = UIScreen.main.scale
        maneuverView.visualInstruction = self
        maneuverView.drivingSide = drivingSide
        maneuverView.visualInstruction = visualInstruction

        return maneuverView.imageRepresentation
    }

    func laneViewImage(
        drivingSide: DrivingSide,
        indication: LaneIndication,
        maneuverDirection: ManeuverDirection?,
        isUsable: Bool,
        useableColor: UIColor,
        unuseableColor: UIColor,
        size: CGSize
    ) -> UIImage? {
        let laneView = LaneView()
        laneView.frame = CGRect(origin: .zero, size: size)
        laneView.primaryColor = useableColor
        laneView.secondaryColor = unuseableColor
        laneView.backgroundColor = .clear
        laneView.maneuverDirection = maneuverDirection
        laneView.indications = indication
        laneView.isUsable = isUsable
        laneView.drivingSide = drivingSide

        return laneView.imageRepresentation
    }

    func lanesViewImage(
        drivingSide: DrivingSide,
        direction: ManeuverDirection?,
        useableColor: UIColor,
        unuseableColor: UIColor,
        size: CGSize,
        scale: CGFloat
    ) -> UIImage? {
        let subimages = components.compactMap { component -> UIImage? in
            if case .lane(
                indications: let indications,
                isUsable: let isUsable,
                preferredDirection: let preferredDirection
            ) = component {
                return laneViewImage(
                    drivingSide: drivingSide,
                    indication: indications,
                    maneuverDirection: preferredDirection ?? direction,
                    isUsable: isUsable,
                    useableColor: useableColor,
                    unuseableColor: unuseableColor,
                    size: CGSize(width: size.height, height: size.height)
                )
            } else {
                return nil
            }
        }

        guard subimages.count > 0 else { return nil }

        UIGraphicsBeginImageContextWithOptions(size, false, scale)

        for (index, image) in subimages.enumerated() {
            let areaSize = CGRect(x: CGFloat(index) * size.height, y: 0, width: size.height, height: size.height)
            image.draw(in: areaSize)
        }

        let newImage: UIImage = UIGraphicsGetImageFromCurrentImageContext()!
        UIGraphicsEndImageContext()

        return newImage
    }

    /// Returns a `CPImageSet` representing the maneuver.
    /// - Parameters:
    ///   - side: Driving side of the road cars and traffic flow.
    ///   - visualInstruction: VisualInstruction of current road progress.
    /// - Returns: An image set with light and dark versions of an image.
    public func maneuverImageSet(side: DrivingSide, visualInstruction: VisualInstruction? = nil) -> CPImageSet? {
        let symbolSize = CGSize(width: 30, height: 30)
        // `CPImageSet` applies `lightContentImage` on a dark background and `darkContentImage`
        // on a light background, so each image is painted with the opposite appearance's label color.
        guard let lightContentImage = maneuverViewImage(
            drivingSide: side,
            visualInstruction: visualInstruction,
            color: UIColor.label.resolvedColor(with: carPlayTraits(.dark)),
            secondaryColor: UIColor.secondaryLabel.resolvedColor(with: carPlayTraits(.dark)),
            size: symbolSize
        ), let darkContentImage = maneuverViewImage(
            drivingSide: side,
            visualInstruction: visualInstruction,
            color: UIColor.label.resolvedColor(with: carPlayTraits(.light)),
            secondaryColor: UIColor.secondaryLabel.resolvedColor(with: carPlayTraits(.light)),
            size: symbolSize
        ) else { return nil }

        return CPImageSet(lightContentImage: lightContentImage, darkContentImage: darkContentImage)
    }

    /// Maneuver glyph painted with ``UIColor/label`` and ``UIColor/secondaryLabel`` for one appearance.
    ///
    /// Assign the result to ``CPManeuver/symbolImage``. CarPlay copies this bitmap, so the caller redraws it when the
    /// head unit changes appearance instead of storing both styles in a ``UIImageAsset``.
    func maneuverSymbolImage(
        side: DrivingSide,
        visualInstruction: VisualInstruction? = nil,
        traits: UITraitCollection
    ) -> UIImage? {
        let paintTraits = guidancePaintTraits(traits)
        return maneuverViewImage(
            drivingSide: side,
            visualInstruction: visualInstruction,
            color: UIColor.label.resolvedColor(with: paintTraits),
            secondaryColor: UIColor.secondaryLabel.resolvedColor(with: paintTraits),
            size: CGSize(width: 30, height: 30)
        )
    }

    /// Returns a `UIImage` representing the maneuver.
    /// - Parameters:
    ///   - side: Driving side of the road cars and traffic flow.
    ///   - visualInstruction: VisualInstruction of current road progress.
    ///   - styleType: The `UIUserInterfaceStyle` that the maneuver will be displayed in.
    /// - Returns: A `UIImage` representing the maneuver.
    func maneuverImage(
        side: DrivingSide,
        visualInstruction: VisualInstruction? = nil,
        type styleType: StyleType?
    ) -> UIImage? {
        let color: UIColor = switch styleType {
        case .day, .none:
            .black
        case .night:
            .white
        }
        return maneuverViewImage(
            drivingSide: side,

            visualInstruction: visualInstruction,
            color: color,
            size: CGSize(width: 30, height: 30)
        )
    }

    /// Returns whether the `VisualInstruction`’s maneuver image should be flipped according to the driving side.
    public func shouldFlipImage(side: DrivingSide) -> Bool {
        switch maneuverType ?? .turn {
        case _ where maneuverDirection == .uTurn:
            return side == .right
        case .takeRoundabout,
             .turnAtRoundabout,
             .takeRotary:
            return side == .left
        default:
            return [.left, .slightLeft, .sharpLeft].contains(maneuverDirection ?? .straightAhead)
        }
    }

    /// Glanceable instruction given the available space, appearance styling, and attachments.
    /// - Parameters:
    ///   - bounds: A closure that calculates the available bounds for the maneuver text.
    ///   - shieldHeight: The height of the shield.
    ///   - window: A `UIWindow` that holds the `UIAppearance` styling properties, preferably the CarPlay window.
    ///   - traitCollection: Custom `UITraitCollection` that is used to control color of the shield icons depending on
    /// various custom situations when actual trait collection is different (e.g. when driving through the tunnel).
    ///   - instructionLabelType: ype, which is inherited from ``InstructionLabel`` and will be used for showing a
    /// visual instruction.
    /// - Returns:  An `NSAttributedString` with maneuver instructions.
    public func carPlayManeuverLabelAttributedText<T: InstructionLabel>(
        bounds: @escaping () -> (CGRect),
        shieldHeight: CGFloat,
        window: UIWindow?,
        traitCollection: UITraitCollection? = nil,
        instructionLabelType: T
            .Type? = nil
    ) -> NSAttributedString? {
        let instructionLabel = T()
        instructionLabel.customTraitCollection = traitCollection
        instructionLabel.availableBounds = bounds
        instructionLabel.shieldHeight = shieldHeight

        // Temporarily add the view to the view hierarchy for UIAppearance to work its magic.
        if let carWindow = window {
            // Setting `normalTextColor` before this point would block `UIAppearance` from replacing it.
            carWindow.addSubview(instructionLabel)
            resolveTextColor(of: instructionLabel, with: traitCollection)
            instructionLabel.instruction = self
            instructionLabel.removeFromSuperview()
        } else {
            resolveTextColor(of: instructionLabel, with: traitCollection)
            instructionLabel.instruction = self
        }

        return instructionLabel.attributedText
    }

    /// Returns a `CPImageSet` representing the maneuver lane configuration.
    /// - Parameters:
    ///   - side: Indicates which side of the road cars and traffic flow.
    ///   - direction: `ManeuverType` that contains directional information.
    ///   - scale: The natural scale factor associated with the CarPlay screen.
    /// - Returns: Light and dark representations of an image that contains maneuver lane configuration.
    public func lanesImageSet(
        side: DrivingSide,
        direction: ManeuverDirection?,
        scale: CGFloat
    ) -> CPImageSet? {
        // The `lanesImageMaxSize` size is an estimate of the CarPlay Lane Configuration View.
        // The dimensions are specified in the CarPlay App Programming Guide:
        // https://developer.apple.com/carplay/documentation/CarPlay-App-Programming-Guide.pdf#page=38
        let lanesImageMaxSize = CGSize(width: 120, height: 18)

        let lightTraitCollection = carPlayTraits(.light)
        let lightLaneColors = laneColors(for: lightTraitCollection)
        var lightLanesImage = lanesViewImage(
            drivingSide: side,
            direction: direction,
            useableColor: lightLaneColors.useable,
            unuseableColor: lightLaneColors.unuseable,
            size: CGSize(
                width: CGFloat(laneComponents.count) * lanesImageMaxSize.height,
                height: lanesImageMaxSize.height
            ),
            scale: scale
        )

        let darkTraitCollection = carPlayTraits(.dark)
        let darkLaneColors = laneColors(for: darkTraitCollection)
        var darkLanesImage = lanesViewImage(
            drivingSide: side,
            direction: direction,
            useableColor: darkLaneColors.useable,
            unuseableColor: darkLaneColors.unuseable,
            size: CGSize(
                width: CGFloat(laneComponents.count) * lanesImageMaxSize.height,
                height: lanesImageMaxSize.height
            ),
            scale: scale
        )

        if let lightImage = lightLanesImage,
           let darkImage = darkLanesImage,
           lightImage.size.width > lanesImageMaxSize.width
        {
            let aspectRatio = lanesImageMaxSize.width / lightImage.size.width
            let scaledSize = CGSize(width: lanesImageMaxSize.width, height: lanesImageMaxSize.height * aspectRatio)
            lightLanesImage = lightImage.scaled(to: scaledSize)
            darkLanesImage = darkImage.scaled(to: scaledSize)
        }

        if let lightImage = lightLanesImage,
           let darkImage = darkLanesImage
        {
            // `CPImageSet` applies `lightContentImage` for dark appearance and `d`arkContentImage`
            // for light appearance, because of this `darkImage` is set for `lightContentImage` parameter.
            return CPImageSet(lightContentImage: darkImage, darkContentImage: lightImage)
        }

        return nil
    }

    /// Lane configuration painted with the CarPlay ``LaneView`` appearance colors for one appearance.
    func lanesSymbolImage(
        side: DrivingSide,
        direction: ManeuverDirection?,
        scale: CGFloat,
        traits: UITraitCollection
    ) -> UIImage? {
        // The dimensions are specified in the CarPlay App Programming Guide:
        // https://developer.apple.com/carplay/documentation/CarPlay-App-Programming-Guide.pdf#page=38
        let lanesImageMaxSize = CGSize(width: 120, height: 18)
        let colors = laneColors(for: guidancePaintTraits(traits))
        guard let lanesImage = lanesViewImage(
            drivingSide: side,
            direction: direction,
            useableColor: colors.useable,
            unuseableColor: colors.unuseable,
            size: CGSize(
                width: CGFloat(laneComponents.count) * lanesImageMaxSize.height,
                height: lanesImageMaxSize.height
            ),
            scale: scale
        ) else { return nil }

        guard lanesImage.size.width > lanesImageMaxSize.width else { return lanesImage }
        let aspectRatio = lanesImageMaxSize.width / lanesImage.size.width
        let scaledSize = CGSize(width: lanesImageMaxSize.width, height: lanesImageMaxSize.height * aspectRatio)
        return lanesImage.scaled(to: scaledSize)
    }

    /// CarPlay copies the attributed string, so a dynamic color is resolved for the appearance being drawn.
    ///
    /// `normalTextColor` reflects whatever `UIAppearance` proxy won for this label (global, idiom, or
    /// `whenContainedInInstancesOf:`). If none assigned it, the label still has `StylableLabel`'s `.black` default,
    /// so the semantic default is filled in here instead of through a CarPlay-idiom appearance proxy,
    /// which would outrank and silently discard a customer's own `PrimaryLabel`/`SecondaryLabel` color.
    /// The check uses `hasAssignedNormalTextColor` rather than comparing against `.black`, so a customer who
    /// explicitly configures black keeps it.
    private func resolveTextColor(of label: InstructionLabel, with traitCollection: UITraitCollection?) {
        if !label.hasAssignedNormalTextColor {
            label.normalTextColor = label is SecondaryLabel ? .secondaryLabel : .label
        }
        let traits = guidancePaintTraits(traitCollection ?? carPlayTraits(.light))
        label.normalTextColor = label.normalTextColor.resolvedColor(with: traits)
    }

    /// `LaneView` appearance colors for one CarPlay appearance, resolved because CarPlay copies the bitmap.
    private func laneColors(for traits: UITraitCollection) -> (useable: UIColor, unuseable: UIColor) {
        let appearance = LaneView.appearance(for: traits)
        return (
            appearance.primaryColor.resolvedColor(with: traits),
            appearance.secondaryColor.resolvedColor(with: traits)
        )
    }

    /// `.unspecified` follows the light glyph, matching the previous light/dark image-set selection.
    private func guidancePaintTraits(_ traits: UITraitCollection) -> UITraitCollection {
        carPlayTraits(traits.userInterfaceStyle == .dark ? .dark : .light)
    }

    private func carPlayTraits(_ style: UIUserInterfaceStyle) -> UITraitCollection {
        UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceIdiom: .carPlay),
            UITraitCollection(userInterfaceStyle: style),
        ])
    }
}
