import _MapboxNavigationHelpers
import CarPlay
import Combine
import Foundation
import MapboxDirections
@_spi(CarPlayInternal) import MapboxNavigationCore
@_spi(Restricted) import MapboxMaps

let CarPlayAlternativeIDKey: String = "MBCarPlayAlternativeID"

/// ``CarPlayNavigationViewController`` is a fully-featured turn-by-turn navigation UI for CarPlay.
/// - SeeAlso: ``NavigationViewController``
open class CarPlayNavigationViewController: UIViewController {
    // MARK: Child Views and Styling Configuration

    /// A view indicating what direction the vehicle is traveling towards, snapped to eight cardinal directions in steps
    /// of 45°.
    ///
    /// This view is hidden by default.
    public var compassView: CarPlayCompassView!

    /// A view that displays the current speed limit.
    public var speedLimitView: SpeedLimitView!

    /// A view that displays the current road name.
    public var wayNameView: WayNameView!

    /// Session configuration that is used to track `CPContentStyle` related changes.
    var sessionConfiguration: CPSessionConfiguration!

    /// The interface styles available for display.
    ///
    /// These are the styles available to the view controller’s internal ``StyleManager`` object. In CarPlay, ``Style``
    /// objects primarily affect the appearance of the map, not guidance-related overlay views.
    public var styles: [Style] {
        didSet {
            styleManager?.styles = styles
        }
    }

    /// Controls whether the main route style layer and its casing disappears as the user location puck travels over it.
    /// Defaults to `false`.
    ///
    /// If `true`, the part of the route that has been traversed will be rendered with full transparency, to give the
    /// illusion of a disappearing route. To customize the color that appears on the  traversed section of a route,
    /// override the `traversedRouteColor` property for the `NavigationMapView.appearance()`.
    public var routeLineTracksTraversal: Bool = false {
        didSet {
            navigationMapView?.routeLineTracksTraversal = routeLineTracksTraversal
        }
    }

    /// Toggles displaying alternative routes.
    ///
    /// If enabled, view will draw actual alternative route lines on the map.
    /// Default value is `true`.
    public var showsContinuousAlternatives: Bool {
        get { navigationMapView?.showsAlternatives ?? true }
        set { navigationMapView?.showsAlternatives = newValue }
    }

    /// A Boolean value that determines whether the map annotates the intersections on current step during active
    /// navigation.
    ///
    /// If `true`, the map would display an icon of a traffic control device on the intersection, such as traffic
    /// signal, stop sign, yield sign, or railroad crossing.
    /// Defaults to `true`.
    public var annotatesIntersectionsAlongRoute: Bool = true {
        didSet {
            navigationMapView?.showsIntersectionAnnotations = annotatesIntersectionsAlongRoute
        }
    }

    /// `AlternativeRoute`s user might take during this trip to reach the destination using another road.
    ///
    /// Array contents are updated automatically duting the trip. Alternative routes may be slower or longer then the
    /// main route.
    public var continuousAlternatives: [AlternativeRoute] {
        navigationRoutes.alternativeRoutes
    }

    private func format(
        value: LocationDistance,
        labels: (decreasing: String, increasing: String, equal: String)
    ) -> String {
        switch value {
        case ..<0:
            return labels.decreasing
        case 0:
            return labels.equal
        default:
            return labels.increasing
        }
    }

    func alternativesListTemplate() -> CPListTemplate {
        var variants: [CPListSection] = []
        let distanceFormatter = DistanceFormatter()
        continuousAlternatives.forEach { alternative in
            let title = alternative.route.description
            distanceFormatter.unitMeasurementSystem = unitMeasurementSystem
            distanceFormatter.measurementFormatter.numberFormatter.negativePrefix = ""
            let distanceDeltaText = distanceFormatter.string(from: alternative.distanceDelta)
            let distanceDelta = format(
                value: alternative.distanceDelta,
                labels: (
                    decreasing: String.localizedStringWithFormat(
                        "SHORTER_ALTERNATIVE".localizedString(
                            value: "%@ shorter",
                            comment: "Alternatives selection note about a shorter route distance in any unit."
                        ),
                        distanceDeltaText
                    ),
                    increasing: String.localizedStringWithFormat(
                        "LONGER_ALTERNATIVE".localizedString(
                            value: "%@ longer",
                            comment: "Alternatives selection note about a longer route distance in any unit."
                        ),
                        distanceDeltaText
                    ),
                    equal: "SAME_DISTANCE".localizedString(
                        value: "Same distance",
                        comment: "Alternatives selection note about equal travel distance."
                    )
                )
            )
            let timeDeltaText = DateComponentsFormatter.travelTimeString(
                alternative.expectedTravelTimeDelta,
                signed: false,
                unitStyle: .full
            )
            let timeDelta = format(
                value: alternative.expectedTravelTimeDelta,
                labels: (
                    decreasing: String.localizedStringWithFormat(
                        "FASTER_ALTERNATIVE".localizedString(
                            value: "%@ faster",
                            comment: "Alternatives selection note about a faster route time interval in any unit."
                        ),
                        timeDeltaText
                    ),
                    increasing: String.localizedStringWithFormat(
                        "SLOWER_ALTERNATIVE".localizedString(
                            value: "%@ slower",
                            comment: "Alternatives selection note about a slower route time interval in any unit."
                        ),
                        timeDeltaText
                    ),
                    equal: "SAME_TIME".localizedString(
                        value: "Similar ETA",
                        defaultBundle: .mapboxNavigationUXCore,
                        comment: "Alternatives selection note about equal travel time."
                    )
                )
            )

            let items: [CPListItem] = [CPListItem(
                text: String.localizedStringWithFormat(
                    "ALTERNATIVE_NOTES".localizedString(
                        value: "%1$@ / %2$@",
                        comment: "Combined alternatives selection notes about duration (first slot position) and distance (second slot position) delta."
                    ),
                    timeDelta,
                    distanceDelta
                ),
                detailText: nil
            )]
            items.forEach { (item: CPListItem) in
                item.userInfo = [CarPlayAlternativeIDKey: alternative.id]
                item.handler = { [weak self] _, completion in
                    guard let self else { completion(); return }
                    handleSelection(alternativeRoute: alternative, completionHandler: completion)
                }
            }
            let section = CPListSection(
                items: items,
                header: title,
                sectionIndexTitle: nil
            )
            variants.append(section)
        }

        let alternativesTitle = "CARPLAY_ALTERNATIVES".localizedString(
            value: "Alternatives",
            comment: "Title for alternatives selection list button"
        )

        let template = CPListTemplate(
            title: alternativesTitle,
            sections: variants
        )

        let alternativesEmptyVariantsSubtitle = "CARPLAY_ALTERNATIVES_EMPTY_SUBTITLE".localizedString(
            value: "No alternative routes found.",
            comment: "Subtitle for the alternative list template empty variants"
        )

        template.emptyViewSubtitleVariants = [alternativesEmptyVariantsSubtitle]

        return template
    }

    /// Controls whether night style will be used whenever traversing through a tunnel. Defaults to `true`.
    public var usesNightStyleWhileInTunnel: Bool = true

    /// Controls the styling of CarPlayNavigationViewController and its components.
    ///
    /// The style can be modified programmatically by using ``StyleManager/applyStyle(type:)``.
    public private(set) var styleManager: StyleManager?

    /// This property is not used.
    @available(*, deprecated, message: "This feature no longer has any effect.")
    public var waypointStyle: WaypointStyle = .annotation

    var currentLeg: RouteLeg?
    var buildingWasFound: Bool = false

    var mapTemplate: CPMapTemplate
    var carInterfaceController: CPInterfaceController

    private var isTraversingTunnel = false

    /// Latest head unit appearance from `contentStyleChanged`, kept while the tunnel style overrides it.
    var headUnitContentStyle: CPContentStyle?

    private var currentContentStyle: CPContentStyle {
        headUnitContentStyle ?? sessionConfiguration.contentStyle
    }

    private var isTunnelStyleActive: Bool {
        usesNightStyleWhileInTunnel && isTraversingTunnel
    }

    private var safeTrailingSpeedLimitViewConstraint: NSLayoutConstraint!
    private var trailingSpeedLimitViewConstraint: NSLayoutConstraint!
    private var safeLeadingSpeedLimitViewConstraint: NSLayoutConstraint!
    private var topSpeedLimitViewConstraint: NSLayoutConstraint!
    private var widthSpeedLimitViewConstraint: NSLayoutConstraint!
    private var heightSpeedLimitViewConstraint: NSLayoutConstraint!
    private var speedLimitViewContainer: UIView!
    var hidesSpeedLimitViewWithMapControls = true {
        didSet {
            updateSpeedLimitViewVisibility()
        }
    }

    private var areCarPlayControlsVisible = false {
        didSet {
            updateSpeedLimitViewVisibility()
            updateSpeedLimitViewLayoutIfLoaded()
        }
    }

    private let speedLimitViewVisibilityCoordinator = CarPlaySpeedLimitViewVisibilityCoordinator()
    var safeAreaInsetsBaseline = CarPlaySafeAreaInsetsBaseline()

    private var safeTrailingCompassViewConstraint: NSLayoutConstraint!
    private var safeLeadingCompassViewConstraint: NSLayoutConstraint!

    func setupOrnaments() {
        let compassView = CarPlayCompassView()
        view.addSubview(compassView)

        compassView.topAnchor.constraint(equalTo: view.safeTopAnchor, constant: 5).isActive = true
        safeTrailingCompassViewConstraint = compassView.trailingAnchor.constraint(
            equalTo: view.safeTrailingAnchor,
            constant: -4
        )
        safeLeadingCompassViewConstraint = compassView.leadingAnchor.constraint(
            equalTo: view.safeLeadingAnchor,
            constant: 4
        )
        self.compassView = compassView

        let speedLimitViewContainer = UIView()
        speedLimitViewContainer.translatesAutoresizingMaskIntoConstraints = false
        speedLimitViewContainer.isHidden = true
        view.addSubview(speedLimitViewContainer)

        let speedLimitView = SpeedLimitView()
        speedLimitView.translatesAutoresizingMaskIntoConstraints = false
        speedLimitViewContainer.addSubview(speedLimitView)

        let layout = CarPlaySpeedLimitViewConfiguration.layout(for: speedLimitView.signStandard)
        topSpeedLimitViewConstraint = speedLimitViewContainer.topAnchor.constraint(
            equalTo: view.safeTopAnchor,
            constant: speedLimitViewTopPadding(for: speedLimitView.signStandard)
        )
        safeTrailingSpeedLimitViewConstraint = speedLimitViewContainer.trailingAnchor.constraint(
            equalTo: view.safeTrailingAnchor,
            constant: -layout.sidePadding
        )
        trailingSpeedLimitViewConstraint = speedLimitViewContainer.trailingAnchor.constraint(
            equalTo: view.trailingAnchor,
            constant: -layout.sidePadding
        )
        safeLeadingSpeedLimitViewConstraint = speedLimitViewContainer.leadingAnchor.constraint(
            equalTo: view.safeLeadingAnchor,
            constant: layout.sidePadding
        )
        widthSpeedLimitViewConstraint = speedLimitViewContainer.widthAnchor
            .constraint(equalToConstant: layout.size.width)
        heightSpeedLimitViewConstraint = speedLimitViewContainer.heightAnchor
            .constraint(equalToConstant: layout.size.height)
        speedLimitView.pinInSuperview()

        NSLayoutConstraint.activate([
            topSpeedLimitViewConstraint,
            widthSpeedLimitViewConstraint,
            heightSpeedLimitViewConstraint,
        ])

        self.speedLimitViewContainer = speedLimitViewContainer
        self.speedLimitView = speedLimitView

        let wayNameView: WayNameView = .forAutoLayout()
        wayNameView.containerView.isHidden = true
        wayNameView.containerView.clipsToBounds = true
        wayNameView.label.textAlignment = .center
        view.addSubview(wayNameView)

        NSLayoutConstraint.activate([
            wayNameView.bottomAnchor.constraint(equalTo: view.safeBottomAnchor, constant: -8),
            wayNameView.centerXAnchor.constraint(equalTo: view.safeCenterXAnchor),
            wayNameView.widthAnchor.constraint(lessThanOrEqualTo: view.safeWidthAnchor, multiplier: 0.95),
            wayNameView.heightAnchor.constraint(equalToConstant: 30.0),
        ])

        self.wayNameView = wayNameView
    }

    func updateSpeedLimitViewVisibility() {
        guard isViewLoaded, let speedLimitViewContainer else { return }

        speedLimitViewVisibilityCoordinator.update(speedLimitViewContainer: speedLimitViewContainer) { [weak self] in
            guard let self, let navigationMapView else { return true }

            return CarPlaySpeedLimitViewConfiguration.shouldHideSpeedLimitView(
                activity: mapTemplate.currentActivity,
                cameraState: navigationMapView.navigationCamera.currentCameraState,
                areCarPlayControlsVisible: areCarPlayControlsVisible,
                hidesSpeedLimitViewWithMapControls: hidesSpeedLimitViewWithMapControls,
                isCameraRecenterOffered: false
            )
        }
    }

    func updateWayNameViewVisibility(cameraState: NavigationCameraState? = nil) {
        guard isViewLoaded, let navigationMapView, let wayNameView else { return }

        wayNameView.isHidden = CarPlayWayNameViewConfiguration.shouldHideWayNameView(
            activity: mapTemplate.currentActivity,
            cameraState: cameraState ?? navigationMapView.navigationCamera.currentCameraState
        )
    }

    func updateSpeedLimitViewLayout() {
        let layout = CarPlaySpeedLimitViewConfiguration.layout(for: speedLimitView.signStandard)
        topSpeedLimitViewConstraint.constant = speedLimitViewTopPadding(for: speedLimitView.signStandard)
        safeTrailingSpeedLimitViewConstraint.constant = -layout.sidePadding
        trailingSpeedLimitViewConstraint.constant = -layout.sidePadding
        safeLeadingSpeedLimitViewConstraint.constant = layout.sidePadding
        widthSpeedLimitViewConstraint.constant = layout.size.width
        heightSpeedLimitViewConstraint.constant = layout.size.height
    }

    private func speedLimitViewTopPadding(for signStandard: SignStandard?) -> CGFloat {
        CarPlaySpeedLimitViewConfiguration.topPadding(
            for: signStandard,
            areCarPlayControlsVisible: areCarPlayControlsVisible
        )
    }

    private func updateSpeedLimitViewLayoutIfLoaded() {
        guard isViewLoaded, speedLimitView != nil else { return }
        updateSpeedLimitViewLayout()
    }

    func updateCarPlayControlsVisibility() {
        areCarPlayControlsVisible = CarPlayUtilities.carPlayControlsAreVisible(
            for: view.safeAreaInsets,
            baseline: safeAreaInsetsBaseline
        )
    }

    func setupStyleManager() {
        styleManager = StyleManager(traitCollection: UITraitCollection(userInterfaceIdiom: .carPlay))
        styleManager?.delegate = self
        styleManager?.styles = styles
    }

    /// Updates `CPMapTemplate.tripEstimateStyle` and `CPMapTemplate.guidanceBackgroundColor`.
    func updateMapTemplateStyle(contentStyle: CPContentStyle? = nil) {
        let interfaceStyle = guidanceInterfaceStyle(contentStyle: contentStyle)
        let traits = carPlayTraits(interfaceStyle)
        // CarPlay copies the color it is given and does not retint a previously resolved value when the
        // head unit theme changes, so a delegate-supplied dynamic color is resolved here too.
        let backgroundColor = delegate?.carPlayNavigationViewController(
            self,
            guidanceBackgroundColorFor: interfaceStyle
        )?.resolvedColor(with: traits)
        let semanticBackground = UIColor.systemBackground.resolvedColor(with: traits)
        mapTemplate.guidanceBackgroundColor = backgroundColor ?? semanticBackground
        mapTemplate.tripEstimateStyle = interfaceStyle == .dark ? .dark : .light
    }

    // MARK: Collecting User Feedback

    /// Provides methods for creating and sending user feedback.
    public var eventsManager: NavigationEventsManager {
        core.eventsManager()
    }

    var carFeedbackTemplate: CPGridTemplate!

    /// Shows the interface for providing feedback about the route.
    public func showFeedback() {
        carInterfaceController.pushTemplate(carFeedbackTemplate, animated: true, completion: nil)
    }

    func createFeedbackUI() -> CPGridTemplate {
        let feedbackItems: [FeedbackItem] = [
            ActiveNavigationFeedbackType.falsePositiveTraffic,
            ActiveNavigationFeedbackType.falseNegativeTraffic,
            ActiveNavigationFeedbackType.missingConstruction,
            ActiveNavigationFeedbackType.closure,
            ActiveNavigationFeedbackType.wrongSpeedLimit,
            ActiveNavigationFeedbackType.missingSpeedLimit,
        ].map { $0.generateFeedbackItem() }

        let feedbackButtonHandler: (_: CPGridButton) -> Void = { [weak self] button in
            Task { @MainActor in
                guard let self else { return }
                self.carInterfaceController.safePopTemplate(animated: true)

                guard let feedback = await self.eventsManager.createFeedback() else { return }
                let foundItem = feedbackItems.filter { $0.image == button.image }
                guard let feedbackItem = foundItem.first else { return }
                self.eventsManager.sendFeedback(feedback, type: feedbackItem.type)

                let dismissTitle = "CARPLAY_DISMISS".localizedString(
                    value: "Dismiss",
                    comment: "Title for dismiss button"
                )

                let submittedTitle = "CARPLAY_SUBMITTED_FEEDBACK".localizedString(
                    value: "Submitted",
                    comment: "Alert title that shows when feedback has been submitted"
                )

                let action = CPAlertAction(
                    title: dismissTitle,
                    style: .default,
                    handler: { _ in }
                )

                let alert = CPNavigationAlert(
                    titleVariants: [submittedTitle],
                    subtitleVariants: nil,
                    image: nil,
                    primaryAction: action,
                    secondaryAction: nil,
                    duration: 2.5
                )

                self.mapTemplate.present(navigationAlert: alert, animated: true)
            }
        }

        let buttons: [CPGridButton] = feedbackItems.map {
            return CPGridButton(
                titleVariants: [$0.title.components(separatedBy: "\n").joined(separator: " ")],
                image: $0.image,
                handler: feedbackButtonHandler
            )
        }

        let gridTitle = "CARPLAY_FEEDBACK".localizedString(
            value: "Feedback",
            comment: "Title for feedback template in CarPlay"
        )

        return CPGridTemplate(title: gridTitle, gridButtons: buttons)
    }

    func endOfRouteFeedbackTemplate() -> CPGridTemplate {
        let buttonHandler: (_: CPGridButton) -> Void = { [weak self] button in
            guard let self else { return }

            if button.titleVariants.first != nil {
                core.tripSession().startFreeDrive()
            }

            carInterfaceController.safePopTemplate(animated: true)
            exitNavigation()
        }

        var buttons: [CPGridButton] = []
        let starImage = UIImage(
            named: "star",
            in: .mapboxNavigation,
            compatibleWith: nil
        )!

        let ratingTitle = "RATING_STARS_FORMAT".localizedString(
            value: "%ld star(s) set.",
            comment: "Format for accessibility value of label indicating the existing rating; 1 = number of stars"
        )
        for rating in 1...5 {
            let titleVariant = String.localizedStringWithFormat(ratingTitle, rating)
            let button = CPGridButton(
                titleVariants: [titleVariant],
                image: starImage,
                handler: buttonHandler
            )
            buttons.append(button)
        }

        let gridTitle = "CARPLAY_RATE_RIDE".localizedString(
            value: "Rate your ride",
            comment: "Title for rating template in CarPlay"
        )

        return CPGridTemplate(title: gridTitle, gridButtons: buttons)
    }

    func presentArrivalUI() {
        let arrivalTitle = "CARPLAY_ARRIVED".localizedString(
            value: "You have arrived",
            comment: "Title on arrival action sheet"
        )

        let arrivalMessage = "CARPLAY_ARRIVED_MESSAGE".localizedString(
            value: "What would you like to do?",
            comment: "Message on arrival action sheet"
        )

        let exitTitle = "CARPLAY_EXIT_NAVIGATION".localizedString(
            value: "Exit navigation",
            comment: "Title on the exit button in the arrival form"
        )

        let exitAction = CPAlertAction(title: exitTitle, style: .cancel) { _ in
            self.exitNavigation()
            self.dismiss(animated: true)
        }

        let rateTitle = "CARPLAY_RATE_TRIP".localizedString(
            value: "Rate your trip",
            comment: "Title on rate button in CarPlay"
        )

        let rateAction = CPAlertAction(title: rateTitle, style: .default) { _ in
            self.carInterfaceController.pushTemplate(self.endOfRouteFeedbackTemplate(), animated: true, completion: nil)
        }

        let alert = CPActionSheetTemplate(
            title: arrivalTitle,
            message: arrivalMessage,
            actions: [rateAction, exitAction]
        )

        carInterfaceController.dismissTemplate(animated: true, completion: nil)
        carInterfaceController.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: Navigating the Route

    /// The view controller’s delegate, that is used by the ``CarPlayManager``.
    ///
    /// Do not overwrite this property and use ``CarPlayManagerDelegate`` methods directly.
    public weak var delegate: CarPlayNavigationViewControllerDelegate?

    /// ``CarPlayManager`` instance, which contains main `UIWindow` content and is used by
    /// ``CarPlayNavigationViewController`` for presentation.
    public var carPlayManager: CarPlayManager

    /// The map view showing the route and the user’s location.
    ///
    /// If you replace its ``NavigationMapView/puckType``, call ``restoreDefaultPuckType()`` to restore the SDK-selected
    /// configuration for the connected CarPlay display.
    public fileprivate(set) var navigationMapView: NavigationMapView?

    /// Restores the SDK-selected 3D puck configuration for the connected CarPlay display.
    ///
    /// Use this method after replacing ``NavigationMapView/puckType`` with a custom puck. The restored configuration
    /// depends on the connected CarPlay screen resolution.
    @_spi(Experimental)
    @MainActor
    public func restoreDefaultPuckType() {
        navigationMapView?.puckType = defaultPuckType
    }

    var carSession: CPNavigationSession!

    /// Begins a navigation session along the given trip.
    ///
    /// - Parameter trip: The trip to begin navigating along.
    public func startNavigationSession(for trip: CPTrip) {
        carSession = mapTemplate.startNavigationSession(for: trip)
    }

    /// Ends the current navigation session.
    ///
    /// - Parameter canceled: A Boolean value indicating whether this method is being called because the user intends to
    /// cancel the trip, as opposed to letting it run to completion.
    public func exitNavigation(byCanceling canceled: Bool = false) {
        carSession.finishTrip()

        delegate?.carPlayNavigationViewControllerWillDismiss(self, byCanceling: canceled)

        dismiss(animated: true) {
            self.delegate?.carPlayNavigationViewControllerDidDismiss(self, byCanceling: canceled)
        }
    }

    private var currentVisualInstruction: VisualInstructionBanner?
    private var renderedManeuverInterfaceStyle: UIUserInterfaceStyle?
    private let core: MapboxNavigation
    private var navigationRoutes: NavigationRoutes
    private let accessToken: String
    /// Rendering options captured by ``CarPlayManager`` from the connected CarPlay screen.
    ///
    /// These options must be assigned before the view loads because the map renderer's pixel ratio is immutable.
    private var mapOptions = MapOptions()
    /// Whether to use map overlays sized for a compact CarPlay display.
    ///
    /// This value must be assigned before the view loads.
    private var usesCompactMapOverlays = false
    private var defaultPuckType: PuckType {
        let configuration: Puck3DConfiguration = usesCompactMapOverlays
            ? .carPlayCompact
            : .carPlayHD
        return .puck3D(configuration)
    }

    @MainActor
    func configureMap(
        mapOptions: MapOptions,
        usesCompactMapOverlays: Bool
    ) {
        precondition(!isViewLoaded, "Map configuration must be applied before loading the view.")
        self.mapOptions = mapOptions
        self.usesCompactMapOverlays = usesCompactMapOverlays
    }

    /// Creates a new CarPlay navigation view controller for the given route controller and user interface.
    /// - Parameters:
    ///   - accessToken: Holds information about your access token which used to initialize Mapbox Navigation SDK.
    ///   - core: An entry point for interacting with the Mapbox Navigation SDK.
    ///   - mapTemplate: The map template visible during the navigation session.
    ///   - interfaceController: The interface controller for CarPlay.
    ///   - manager: The manager for CarPlay.
    ///   - styles: The interface styles that the view controller’s internal ``StyleManager`` object can select from for
    /// display.
    ///   - navigationRoutes: The object, containing all information of routes that will show.
    /// - Postcondition: Call ``startNavigationSession(for:)`` after initializing this object to begin navigation.
    public required init(
        accessToken: String,
        core: MapboxNavigation,
        mapTemplate: CPMapTemplate,
        interfaceController: CPInterfaceController,
        manager: CarPlayManager,
        styles: [Style]? = nil,
        navigationRoutes: NavigationRoutes
    ) {
        self.accessToken = accessToken
        self.core = core
        self.mapTemplate = mapTemplate
        self.carInterfaceController = interfaceController
        self.carPlayManager = manager
        self.styles = styles ?? [StandardDayStyle(), StandardNightStyle()]
        self.navigationRoutes = navigationRoutes

        super.init(nibName: nil, bundle: nil)
        self.carFeedbackTemplate = createFeedbackUI()

        self.sessionConfiguration = CPSessionConfiguration(delegate: self)
    }

    @available(*, unavailable)
    public required init?(coder decoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        suspendNotifications()
    }

    override public func viewDidLoad() {
        super.viewDidLoad()

        setupOrnaments()
        setupNavigationMapView()
        setupStyleManager()
        updateCarPlayControlsVisibility()

        observeNotifications()
        core.tripSession().startActiveGuidance(with: navigationRoutes, startLegIndex: 0)
        carPlayManager.delegate?.carPlayManagerDidBeginNavigation(carPlayManager)
    }

    override open func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        applyStyleIfNeeded(currentContentStyle)
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        suspendNotifications()
    }

    override public func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            updateMapTemplateStyle()
            updateManeuvers()
        }
    }

    override public func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()

        // Trigger update of view constraints to correctly position views like `SpeedLimitView` and
        // `CarPlayCompassView`.
        view.setNeedsUpdateConstraints()
        // Learn the persistent side inset, such as the CarPlay apps panel, before detecting transient controls.
        safeAreaInsetsBaseline.update(with: view.safeAreaInsets)
        updateCarPlayControlsVisibility()
    }

    func applyStyleIfNeeded(_ contentStyle: CPContentStyle) {
        // While traversing a tunnel with night style enabled, the head unit's appearance is recorded
        // (`headUnitContentStyle`) but not applied; `checkTunnelState` applies it once the tunnel ends.
        guard !isTunnelStyleActive else { return }

        if contentStyle.contains(.dark) {
            styleManager?.applyStyle(type: .night)
        } else if contentStyle.contains(.light) {
            styleManager?.applyStyle(type: .day)
        }
    }

    override public func updateViewConstraints() {
        // Place the speed-limit view with the CarPlay map buttons, and keep the compass on the opposite side.
        // While the baseline is still settling, current asymmetric safe-area insets provide the initial side.
        switch safeAreaInsetsBaseline.mapButtonsPlacement(for: view.safeAreaInsets) {
        case .leading:
            safeLeadingCompassViewConstraint.isActive = false
            safeTrailingCompassViewConstraint.isActive = true

            safeLeadingSpeedLimitViewConstraint.isActive = true
            safeTrailingSpeedLimitViewConstraint.isActive = false
            trailingSpeedLimitViewConstraint.isActive = false
        case .trailing:
            safeLeadingCompassViewConstraint.isActive = true
            safeTrailingCompassViewConstraint.isActive = false

            safeLeadingSpeedLimitViewConstraint.isActive = false
            if CarPlayUtilities.usesSafeTrailingConstraint(for: view.safeAreaInsets) {
                safeTrailingSpeedLimitViewConstraint.isActive = true
                trailingSpeedLimitViewConstraint.isActive = false
            } else {
                safeTrailingSpeedLimitViewConstraint.isActive = false
                trailingSpeedLimitViewConstraint.isActive = true
            }
        }

        super.updateViewConstraints()
    }

    private var lifetimeSubscriptions: Set<AnyCancellable> = []

    func setupNavigationMapView() {
        let location = core.navigation().locationMatching.map(\.enhancedLocation).eraseToAnyPublisher()
        let routeProgress = core.navigation().routeProgress.map { $0?.routeProgress }.eraseToAnyPublisher()
        let navigationMapView = NavigationMapView(
            location: location,
            routeProgress: routeProgress,
            routeRefreshing: core.navigation().routeRefreshing.eraseToAnyPublisher(),
            navigationCameraType: .carPlay,
            mapOptions: mapOptions
        )
        if usesCompactMapOverlays {
            navigationMapView.routeLineWidthMultiplier = CarPlayUtilities.compactRouteLineWidthMultiplier
        }
        navigationMapView.delegate = self
        navigationMapView.translatesAutoresizingMaskIntoConstraints = false

        // Reapply runtime styling changes each time the style changes.
        navigationMapView.mapView.mapboxMap.onStyleLoaded.sink { [weak self] _ in
            guard let self else { return }
            self.navigationMapView?.localizeLabels()
        }.store(in: &lifetimeSubscriptions)

        navigationMapView.puckType = defaultPuckType

        navigationMapView.mapView.ornaments.options.compass.visibility = .hidden
        navigationMapView.mapView.ornaments.options.logo.visibility = .hidden
        navigationMapView.mapView.ornaments.options.attributionButton.visibility = .hidden

        navigationMapView.navigationCamera.update(cameraState: .following)

        view.insertSubview(navigationMapView, at: 0)
        navigationMapView.pinInSuperview()

        self.navigationMapView = navigationMapView
        updateWayNameViewVisibility()
    }

    private var directionsOptions: DirectionsOptions? {
        navigationRoutes.mainRoute.directionsOptions
    }

    private var locale: Locale {
        directionsOptions?.locale ?? carPlayManager.coreConfig.locale
    }

    private var unitMeasurementSystem: UnitMeasurementSystem {
        directionsOptions?.unitMeasurementSystem ?? locale.unitMeasurementSystem
    }

    private func localized(measurement: Measurement<UnitLength>) -> Measurement<UnitLength> {
        measurement.localized(into: locale, unitMeasurementSystem: unitMeasurementSystem)
    }

    // MARK: Notifications Observer Methods

    private var cancellable: Set<AnyCancellable> = []

    func observeNotifications() {
        core.navigation().routeProgress.sink { [weak self] progress in
            self?.progressDidChange(progress?.routeProgress)
        }
        .store(in: &cancellable)

        core.navigation().waypointsArrival
            .removeDuplicates()
            .sink { [weak self] state in
                if let event = state.event as? WaypointArrivalStatus.Events.ToWaypoint {
                    self?.didArrive(at: event.waypoint, isFinal: false)
                } else if let event = state.event as? WaypointArrivalStatus.Events.ToFinalDestination {
                    self?.didArrive(at: event.destination, isFinal: true)
                }
            }
            .store(in: &cancellable)

        core.tripSession().navigationRoutes
            .sink { [weak self] routes in
                self?.refresh(with: routes)
            }
            .store(in: &cancellable)

        core.navigation().bannerInstructions
            .sink { [weak self] _ in
                self?.updateManeuvers()
            }
            .store(in: &cancellable)

        core.navigation().locationMatching.sink { [weak self] state in
            self?.didUpdateRoadNameFromStatus(state)
        }
        .store(in: &cancellable)
    }

    func suspendNotifications() {
        cancellable.forEach { $0.cancel() }
    }

    func progressDidChange(_ routeProgress: RouteProgress?) {
        guard let routeProgress,
              let location = core.navigation().currentLocationMatching?.enhancedLocation
        else {
            return
        }
        // Check to see if we're in a tunnel.
        checkTunnelState(at: location, along: routeProgress)

        let congestionLevel = routeProgress.averageCongestionLevelRemainingOnLeg ?? .unknown
        guard let maneuver = carSession.upcomingManeuvers.first else { return }

        let routeDistance = localized(measurement: Measurement(distance: routeProgress.distanceRemaining))
        // Show "1 min" instead of "0 min" when less than 1 min remaining
        var timeRemaining = routeProgress.durationRemaining
        timeRemaining = timeRemaining > 0 ? max(timeRemaining, 60) : timeRemaining
        let routeEstimates = CPTravelEstimates(
            distanceRemaining: routeDistance,
            timeRemaining: timeRemaining
        )
        mapTemplate.update(routeEstimates, for: carSession.trip, with: congestionLevel.asCPTimeRemainingColor)

        let stepProgress = routeProgress.currentLegProgress.currentStepProgress
        let stepDistance = localized(measurement: Measurement(distance: stepProgress.distanceRemaining))
        let stepEstimates = CPTravelEstimates(
            distanceRemaining: stepDistance,
            timeRemaining: stepProgress.durationRemaining
        )
        carSession.updateEstimates(stepEstimates, for: maneuver)

        if let compassView, !compassView.isHidden {
            compassView.course = location.course
        }

        if let speedLimitView {
            let signStandard = routeProgress.currentLegProgress.currentStep.speedLimitSignStandard
            if speedLimitView.signStandard != signStandard {
                speedLimitView.signStandard = signStandard
                updateSpeedLimitViewLayout()
            }
            speedLimitView.speedLimit = routeProgress.currentLegProgress.currentSpeedLimit
            speedLimitView.currentSpeed = location.speed
        }
    }

    var tunnelAuthority: TunnelAuthority = .liveValue

    func checkTunnelState(at location: CLLocation, along progress: RouteProgress) {
        let inTunnel = tunnelAuthority.isInTunnel(location, progress)

        // Entering tunnel
        if !isTraversingTunnel, inTunnel {
            isTraversingTunnel = true

            if usesNightStyleWhileInTunnel,
               styleManager?.currentStyle?.styleType != .night
            {
                styleManager?.applyStyle(type: .night)
            }
            updateMapTemplateStyle()
            updateManeuvers()
        }

        // Exiting tunnel
        if isTraversingTunnel, !inTunnel {
            isTraversingTunnel = false
            styleManager?.timeOfDayChanged()

            applyStyleIfNeeded(currentContentStyle)
            updateMapTemplateStyle()
            updateManeuvers()
        }
    }

    func didArrive(at waypoint: Waypoint, isFinal: Bool) {
        let shouldPresentArrivalUI = delegate?.carPlayNavigationViewController(
            self,
            shouldPresentArrivalUIFor: waypoint
        ) ?? true

        if isFinal, shouldPresentArrivalUI {
            presentArrivalUI()
        } else if shouldPresentArrivalUI {
            presentWaypointArrivalUI(for: waypoint)
        }
    }

    func refresh(with routes: NavigationRoutes?) {
        if let routes {
            navigationRoutes = routes
            navigationMapView?.show(routes, routeAnnotationKinds: [])
        } else {
            navigationMapView?.removeRoutes()
        }
    }

    func didUpdateRoadNameFromStatus(_ state: MapMatchingState) {
        let roadNameFromStatus = state.roadName?.text

        if let roadName = roadNameFromStatus?.nonEmptyString {
            wayNameView.label.updateRoad(
                roadName: roadName,
                representation: state.roadName?.routeShieldRepresentation,
                idiom: .carPlay
            )
            wayNameView.containerView.isHidden = false
        } else {
            wayNameView.text = nil
            wayNameView.containerView.isHidden = true
        }
    }

    func updateManeuvers(contentStyle: CPContentStyle? = nil) {
        let interfaceStyle = guidanceInterfaceStyle(contentStyle: contentStyle)
        guard let routeProgress = core.navigation().currentRouteProgress?.routeProgress,
              let visualInstruction = routeProgress.currentLegProgress.currentStepProgress.currentVisualInstruction,
              Self.shouldRefreshManeuvers(
                  instructionChanged: visualInstruction != currentVisualInstruction,
                  renderedStyle: renderedManeuverInterfaceStyle,
                  interfaceStyle: interfaceStyle
              )
        else { return }
        currentVisualInstruction = visualInstruction
        renderedManeuverInterfaceStyle = interfaceStyle
        let guidanceTraits = carPlayTraits(interfaceStyle)
        let step = routeProgress.currentLegProgress.currentStep
        let primaryManeuver = CPManeuver()
        let distance = localized(measurement: Measurement(distance: step.distance))
        primaryManeuver.initialTravelEstimates = CPTravelEstimates(
            distanceRemaining: distance,
            timeRemaining: step.expectedTravelTime
        )

        // Just incase, set some default text
        var text = visualInstruction.primaryInstruction.text ?? step.instructions
        if let secondaryText = visualInstruction.secondaryInstruction?.text {
            text += "\n\(secondaryText)"
        }
        primaryManeuver.instructionVariants = [text]

        // Draw the arrow for the appearance CarPlay is showing now. The bitmap is not updated in place.
        primaryManeuver.symbolImage = visualInstruction.primaryInstruction.maneuverSymbolImage(
            side: visualInstruction.drivingSide,
            visualInstruction: visualInstruction.primaryInstruction,
            traits: guidanceTraits
        )

        let junctionImage = guidanceViewManeuverRepresentation(for: visualInstruction)
        primaryManeuver.junctionImage = junctionImage

        // Estimating the width of Apple's maneuver view
        let bounds: () -> (CGRect) = {
            let widthOfManeuverView = min(
                self.view.bounds.width - self.view.safeArea.left,
                self.view.bounds.width - self.view.safeArea.right
            )
            return CGRect(x: 0, y: 0, width: widthOfManeuverView, height: 30)
        }

        // Over a certain height, CarPlay devices downsize the image and CarPlay simulators hide the image.
        let shieldHeight: CGFloat = 16
        let maximumImageSize = CGSize(width: .infinity, height: shieldHeight)
        let imageRendererFormat = UIGraphicsImageRendererFormat(for: UITraitCollection(userInterfaceIdiom: .carPlay))
        if let window = carPlayManager.carWindow {
            imageRendererFormat.scale = window.screen.scale
        }

        if let attributedPrimary = visualInstruction.primaryInstruction.carPlayManeuverLabelAttributedText(
            bounds: bounds,
            shieldHeight: shieldHeight,
            window: carPlayManager.carWindow,
            traitCollection: guidanceTraits,
            instructionLabelType: PrimaryLabel.self
        ) {
            let instruction = NSMutableAttributedString(attributedString: attributedPrimary)

            if let attributedSecondary = visualInstruction.secondaryInstruction?.carPlayManeuverLabelAttributedText(
                bounds: bounds,
                shieldHeight: shieldHeight,
                window: carPlayManager.carWindow,
                traitCollection: guidanceTraits,
                instructionLabelType: SecondaryLabel.self
            ) {
                instruction.append(NSAttributedString(string: "\n"))
                instruction.append(attributedSecondary)
            }

            instruction.canonicalizeAttachments(
                maximumImageSize: maximumImageSize,
                imageRendererFormat: imageRendererFormat
            )
            primaryManeuver.attributedInstructionVariants = [instruction]
        }

        var maneuvers: [CPManeuver] = [primaryManeuver]

        // Add tertiary information, if available
        if let tertiaryInstruction = visualInstruction.tertiaryInstruction {
            let tertiaryManeuver = CPManeuver()
            if tertiaryInstruction.containsLaneIndications {
                // add lanes visual banner
                if let lanesImage = visualInstruction.tertiaryInstruction?.lanesSymbolImage(
                    side: visualInstruction.drivingSide,
                    direction: visualInstruction.primaryInstruction.maneuverDirection,
                    scale: (carPlayManager.carWindow?.screen ?? UIScreen.main).scale,
                    traits: guidanceTraits
                ) {
                    tertiaryManeuver.symbolImage = lanesImage
                }

                tertiaryManeuver.userInfo = tertiaryInstruction
            } else {
                // add tertiary maneuver text
                tertiaryManeuver.symbolImage = tertiaryInstruction.maneuverSymbolImage(
                    side: visualInstruction.drivingSide,
                    traits: guidanceTraits
                )

                if let text = tertiaryInstruction.text {
                    tertiaryManeuver.instructionVariants = [text]
                }
                if let attributedTertiary = tertiaryInstruction.carPlayManeuverLabelAttributedText(
                    bounds: bounds,
                    shieldHeight: shieldHeight,
                    window: carPlayManager
                        .carWindow,
                    traitCollection: guidanceTraits
                ) {
                    let attributedTertiary = NSMutableAttributedString(attributedString: attributedTertiary)
                    attributedTertiary.canonicalizeAttachments(
                        maximumImageSize: maximumImageSize,
                        imageRendererFormat: imageRendererFormat
                    )
                    tertiaryManeuver.attributedInstructionVariants = [attributedTertiary]
                }
            }

            if let upcomingStep = routeProgress.currentLegProgress.upcomingStep {
                let distance = localized(measurement: Measurement(distance: upcomingStep.distance))
                tertiaryManeuver.initialTravelEstimates = CPTravelEstimates(
                    distanceRemaining: distance,
                    timeRemaining: upcomingStep
                        .expectedTravelTime
                )
            }

            maneuvers.append(tertiaryManeuver)
        }

        carSession.upcomingManeuvers = maneuvers
    }

    /// Same visual instruction still has to be redrawn when the head unit changes appearance.
    /// CarPlay keeps the bitmap and attributed string from the previous update.
    static func shouldRefreshManeuvers(
        instructionChanged: Bool,
        renderedStyle: UIUserInterfaceStyle?,
        interfaceStyle: UIUserInterfaceStyle
    ) -> Bool {
        instructionChanged || renderedStyle != interfaceStyle
    }

    /// Appearance used to resolve semantic guidance colors.
    ///
    /// Tunnel day/night style wins over the head unit. Otherwise an explicit CarPlay content style wins over the view
    /// trait collection, because a theme change can arrive through `CPSessionConfiguration` without a trait update.
    func guidanceInterfaceStyle(contentStyle: CPContentStyle? = nil) -> UIUserInterfaceStyle {
        if isTunnelStyleActive,
           let styleType = styleManager?.currentStyleType
        {
            return styleType == .night ? .dark : .light
        }

        let contentStyle = contentStyle ?? currentContentStyle
        if contentStyle.contains(.dark) {
            return .dark
        }
        if contentStyle.contains(.light) {
            return .light
        }
        return traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }

    private func carPlayTraits(_ style: UIUserInterfaceStyle) -> UITraitCollection {
        UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceIdiom: .carPlay),
            UITraitCollection(userInterfaceStyle: style),
        ])
    }

    /// Returns guidance view image representation if it's present in the current visual instruction.
    /// Since CarPlay doesn't support asynchronous maneuvers update, in case if guidance view image is not present in
    /// cache - download guidance image first and after that trigger maneuvers update.
    ///
    /// In case if image is present in cache - update primary maneuver right away.
    func guidanceViewManeuverRepresentation(for visualInstruction: VisualInstructionBanner?) -> UIImage? {
        guard let quaternaryInstruction = visualInstruction?.quaternaryInstruction,
              let guidanceView = quaternaryInstruction.components.first,
              let cacheKey = guidanceView.cacheKey
        else {
            return nil
        }

        if let cachedImage = ImageRepository.shared.cachedImageForKey(cacheKey) {
            return cachedImage
        } else {
            guard case .guidanceView(let guidanceViewImageRepresentation, _) = guidanceView,
                  let guidanceImageURL = guidanceViewImageRepresentation.imageURL
            else {
                return nil
            }

            let guidanceViewImageURL = guidanceImageURL.addingMapboxAccessToken(accessToken)

            ImageRepository.shared.imageWithURL(
                guidanceViewImageURL,
                cacheKey: cacheKey
            ) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.updateManeuvers()
                }
            }

            return nil
        }
    }

    func presentWaypointArrivalUI(for waypoint: Waypoint) {
        var title = "CARPLAY_ARRIVED".localizedString(
            value: "You have arrived",
            comment: "Title on arrival action sheet"
        )

        if let name = waypoint.name {
            title = name
        }

        let continueTitle = "CARPLAY_CONTINUE".localizedString(
            value: "Continue",
            comment: "Title on continue button in CarPlay"
        )

        let continueAlert = CPAlertAction(title: continueTitle, style: .default) { [weak self] _ in
            guard let self else { return }
            carInterfaceController.dismissTemplate(animated: true, completion: nil)
        }

        let waypointArrival = CPAlertTemplate(titleVariants: [title], actions: [continueAlert])
        // Template has to be dismissed because only one template may be presented at a time.
        carInterfaceController.dismissTemplate(animated: true, completion: nil)
        carInterfaceController.presentTemplate(waypointArrival, animated: true, completion: nil)
    }
}

// MARK: StyleManagerDelegate Methods

extension CarPlayNavigationViewController: StyleManagerDelegate {
    public func location(for styleManager: StyleManager) -> CLLocation? {
        if let location = core.navigation().currentLocationMatching?.enhancedLocation {
            return location
        } else {
            return nil
        }
    }

    public func styleManager(_ styleManager: StyleManager, didApply style: Style) {
        let styleURI = StyleURI(url: style.mapStyleURL)
        if let navigationMapView {
            style.applyMapStyle(to: navigationMapView)
        }

        wayNameView?.label.updateStyle(styleURI: styleURI, idiom: .carPlay)
        updateMapTemplateStyle()
        updateManeuvers()
    }

    public func styleManagerDidRefreshAppearance(_ styleManager: StyleManager) {
        guard let mapboxMap = navigationMapView?.mapView.mapboxMap,
              let styleURI = mapboxMap.styleURI else { return }

        mapboxMap.loadStyle(styleURI, transition: nil) { error in
            if let error {
                Log.error(
                    "Failed to load \(styleURI) with error: \(error.localizedDescription).",
                    category: .navigationUI
                )
            }
        }
    }
}

// MARK: NavigationMapViewDelegate Methods

extension CarPlayNavigationViewController: NavigationMapViewDelegate {
    public func navigationMapView(
        _ navigationMapView: NavigationMapView,
        waypointCircleLayerWithIdentifier identifier: String,
        sourceIdentifier: String
    ) -> CircleLayer? {
        delegate?.carPlayNavigationViewController(
            self,
            waypointCircleLayerWithIdentifier: identifier,
            sourceIdentifier: sourceIdentifier
        )
    }

    public func navigationMapView(
        _ navigationMapView: NavigationMapView,
        waypointSymbolLayerWithIdentifier identifier: String,
        sourceIdentifier: String
    ) -> SymbolLayer? {
        delegate?.carPlayNavigationViewController(
            self,
            waypointSymbolLayerWithIdentifier: identifier,
            sourceIdentifier: sourceIdentifier
        )
    }

    public func navigationMapView(
        _ navigationMapView: NavigationMapView,
        shapeFor waypoints: [Waypoint],
        legIndex: Int
    ) -> FeatureCollection? {
        delegate?.carPlayNavigationViewController(
            self,
            shapeFor: waypoints,
            legIndex: legIndex
        )
    }

    public func navigationMapView(
        _ navigationMapView: NavigationMapView,
        routeLineLayerWithIdentifier identifier: String,
        sourceIdentifier: String
    ) -> LineLayer? {
        delegate?.carPlayNavigationViewController(
            self,
            routeLineLayerWithIdentifier: identifier,
            sourceIdentifier: sourceIdentifier
        )
    }

    public func navigationMapView(
        _ navigationMapView: NavigationMapView,
        routeCasingLineLayerWithIdentifier identifier: String,
        sourceIdentifier: String
    ) -> LineLayer? {
        delegate?.carPlayNavigationViewController(
            self,
            routeCasingLineLayerWithIdentifier: identifier,
            sourceIdentifier: sourceIdentifier
        )
    }

    public func navigationMapView(
        _ navigationMapView: NavigationMapView,
        routeRestrictedAreasLineLayerWithIdentifier identifier: String,
        sourceIdentifier: String
    ) -> LineLayer? {
        delegate?.carPlayNavigationViewController(
            self,
            routeRestrictedAreasLineLayerWithIdentifier: identifier,
            sourceIdentifier: sourceIdentifier
        )
    }

    public func navigationMapView(_ navigationMapView: NavigationMapView, willAdd layer: Layer) -> Layer? {
        delegate?.carPlayNavigationViewController(self, willAdd: layer)
    }
}

extension CarPlayNavigationViewController: CPSessionConfigurationDelegate {
    public func sessionConfiguration(
        _ sessionConfiguration: CPSessionConfiguration,
        contentStyleChanged contentStyle: CPContentStyle
    ) {
        headUnitContentStyle = contentStyle
        applyStyleIfNeeded(contentStyle)
        updateMapTemplateStyle(contentStyle: contentStyle)
        updateManeuvers(contentStyle: contentStyle)
    }
}

extension CarPlayNavigationViewController {
    func handleSelection(
        alternativeRoute: AlternativeRoute,
        completionHandler: @escaping () -> Void
    ) {
        // Selected a list item for switching to alternative route.
        Task { @MainActor in
            if let routes = await navigationRoutes.selecting(alternativeRoute: alternativeRoute) {
                self.navigationRoutes = routes
                let startLegIndex = core.navigation().currentRouteProgress?.routeProgress.legIndex ?? 0
                core.tripSession().startActiveGuidance(with: routes, startLegIndex: startLegIndex)

                navigationMapView?.show(routes, routeAnnotationKinds: [])
                try await self.carInterfaceController.popTemplate(animated: true)
            }
            completionHandler()
        }
    }
}
