import _MapboxNavigationTestHelpers
import MapboxCommon
import MapboxMaps
@testable import MapboxNavigationCore
import MapboxNavigationNative_Private
import XCTest

final class PredictiveCacheManagerTests: XCTestCase {
    var mapView: MapView!
    var manager: PredictiveCacheManager!

    var tileStore: TileStore!
    var tilesetDescriptor: TilesetDescriptor!
    var predictiveCacheConfig: PredictiveCacheConfig!
    var navigator: NavigationNativeNavigator!
    var navNavigator: NativeNavigatorSpy!

    let delay: TimeInterval = 0.1

    override func setUp() async throws {
        try? await super.setUp()

        navNavigator = NativeNavigatorSpy()
        navigator = await NavigationNativeNavigator(navigator: navNavigator, locale: .current)
        mapView = await MapView(frame: CGRect(x: 0, y: 0, width: 100, height: 200))
        predictiveCacheConfig = PredictiveCacheConfig()
        let path = NSTemporaryDirectory()
        tileStore = TileStore.shared(for: URL(fileURLWithPath: path))
        tilesetDescriptor = TilesetDescriptorFactory.build(forDataset: "", version: "1", includeAdas: false)

        predictiveCacheConfig.predictiveCacheMapsConfig.maximumConcurrentRequests = 3
        predictiveCacheConfig.predictiveCacheMapsConfig.locationConfig.currentLocationRadius = 30
        predictiveCacheConfig.predictiveCacheMapsConfig.locationConfig.destinationLocationRadius = 300
        predictiveCacheConfig.predictiveCacheMapsConfig.locationConfig.routeBufferRadius = 3000

        predictiveCacheConfig.predictiveCacheNavigationConfig.locationConfig.currentLocationRadius = 40
        predictiveCacheConfig.predictiveCacheNavigationConfig.locationConfig.destinationLocationRadius = 400
        predictiveCacheConfig.predictiveCacheNavigationConfig.locationConfig.routeBufferRadius = 4000

        let searchConfig = PredictiveCacheSearchConfig(
            locationConfig: PredictiveCacheLocationConfig(
                currentLocationRadius: 50,
                routeBufferRadius: 500,
                destinationLocationRadius: 5000
            ),
            searchTilesetDescriptor: TilesetDescriptorFactory.build(
                forDataset: "mbx-gen2",
                version: "1",
                includeAdas: false
            )
        )
        predictiveCacheConfig.predictiveCacheSearchConfig = searchConfig
    }

    @MainActor
    func testCreateNavigationController() async {
        predictiveCacheConfig.predictiveCacheSearchConfig = nil
        let manager = PredictiveCacheManager(predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore)
        manager.attach(navigator)

        let expectedOptions = predictiveCacheConfig.predictiveCacheNavigationConfig.locationConfig
        XCTAssertNil(navNavigator.passedTileStore)
        XCTAssertNil(navNavigator.passedDescriptorsTrackerOptions)
        XCTAssertEqual(
            navNavigator.passedNavigationTrackerOptions?.currentLocationRadius,
            UInt32(expectedOptions.currentLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedNavigationTrackerOptions?.destinationLocationRadius,
            UInt32(expectedOptions.destinationLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedNavigationTrackerOptions?.routeBufferRadius,
            UInt32(expectedOptions.routeBufferRadius)
        )

        navNavigator.passedNavigationTrackerOptions = nil

        manager.updateMapControllers(mapView: mapView)

        XCTAssertNil(navNavigator.passedNavigationTrackerOptions, "Does not recreate navigation controller")
    }

    @MainActor
    func testCreateNavigationAndMapController() {
        let manager = PredictiveCacheManager(predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore)
        manager.attach(navigator)
        manager.updateMapControllers(mapView: mapView)

        let expectedMapOptions = predictiveCacheConfig.predictiveCacheMapsConfig.locationConfig
        XCTAssertEqual(navNavigator.passedTileStore, tileStore)
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.currentLocationRadius,
            UInt32(expectedMapOptions.currentLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.destinationLocationRadius,
            UInt32(expectedMapOptions.destinationLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.routeBufferRadius,
            UInt32(expectedMapOptions.routeBufferRadius)
        )
        let previousDescriptors = navNavigator.passedDescriptors
        XCTAssertEqual(navNavigator.passedDescriptors?.count, 1)

        navNavigator.passedDescriptorsTrackerOptions = nil
        navNavigator.passedNavigationTrackerOptions = nil

        manager.updateMapControllers(mapView: mapView)

        XCTAssertNotNil(navNavigator.passedDescriptorsTrackerOptions, "Create new map controller")
        XCTAssertEqual(navNavigator.passedDescriptors?.count, 1)
        XCTAssertNotEqual(navNavigator.passedDescriptors, previousDescriptors)
    }

    @MainActor
    // TODO: handle dataset controllers in PredictiveCache
    func disable_testCreateDatasetController() {
        let manager = PredictiveCacheManager(
            predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore, styleSourcePaths: ["first"]
        )
        manager.attach(navigator)
        manager.updateMapControllers(mapView: mapView)

        let expectedMapOptions = predictiveCacheConfig.predictiveCacheMapsConfig.locationConfig
        XCTAssertEqual(
            navNavigator.passedDatasetTrackerOptions?.currentLocationRadius,
            UInt32(expectedMapOptions.currentLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedDatasetTrackerOptions?.destinationLocationRadius,
            UInt32(expectedMapOptions.destinationLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedDatasetTrackerOptions?.routeBufferRadius,
            UInt32(expectedMapOptions.routeBufferRadius)
        )

        XCTAssertEqual(navNavigator.passedCacheOptions?.dataset, "first")
        XCTAssertEqual(navNavigator.passedCacheOptions?.dataDomain, .maps)
        XCTAssertEqual(navNavigator.passedCacheOptions?.version, "")
        XCTAssertEqual(
            navNavigator.passedCacheOptions?.concurrency,
            predictiveCacheConfig.predictiveCacheMapsConfig.maximumConcurrentRequests
        )
        XCTAssertEqual(navNavigator.passedCacheOptions?.maxAverageDownloadBytesPerSecond, 0)

        navNavigator.passedDatasetTrackerOptions = nil
        manager.updateMapControllers(mapView: mapView)

        XCTAssertNil(navNavigator.passedDatasetTrackerOptions)
    }

    @MainActor
    func testCreateSearchController() throws {
        let manager = PredictiveCacheManager(predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore)
        XCTAssertNotNil(
            predictiveCacheConfig.predictiveCacheSearchConfig?.searchTilesetDescriptor,
            "Requires predictiveCacheConfig to contain a search tileset descriptor"
        )

        manager.attach(navigator)

        let expectedOptions = try XCTUnwrap(predictiveCacheConfig.predictiveCacheSearchConfig?.locationConfig)
        XCTAssertNotNil(navNavigator.passedTileStore)
        XCTAssertNil(navNavigator.passedDatasetTrackerOptions)

        XCTAssertNotNil(navNavigator.passedDescriptorsTrackerOptions)
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.currentLocationRadius,
            UInt32(expectedOptions.currentLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.destinationLocationRadius,
            UInt32(expectedOptions.destinationLocationRadius)
        )
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.routeBufferRadius,
            UInt32(expectedOptions.routeBufferRadius)
        )

        navNavigator.passedNavigationTrackerOptions = nil

        manager.updateMapControllers(mapView: mapView)

        XCTAssertNil(navNavigator.passedNavigationTrackerOptions, "Does not recreate navigation controller")
    }

    @MainActor
    func testCreateMapControllerFromMapboxMap() {
        predictiveCacheConfig.predictiveCacheSearchConfig = nil
        let manager = PredictiveCacheManager(predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore)
        manager.attach(navigator)

        manager.updateMapControllers(mapboxMap: mapView.mapboxMap)

        let expectedMapOptions = predictiveCacheConfig.predictiveCacheMapsConfig.locationConfig
        XCTAssertNotNil(manager.mapController)
        XCTAssertEqual(navNavigator.passedTileStore, tileStore)
        XCTAssertEqual(navNavigator.passedDescriptors?.count, 1)
        XCTAssertEqual(
            navNavigator.passedDescriptorsTrackerOptions?.routeBufferRadius,
            UInt32(expectedMapOptions.routeBufferRadius)
        )
    }

    @MainActor
    func testCreateMapControllerWhenNavigatorAttachesAfterMap() {
        predictiveCacheConfig.predictiveCacheSearchConfig = nil
        let manager = PredictiveCacheManager(predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore)

        manager.updateMapControllers(mapView: mapView)
        XCTAssertNil(manager.mapController, "No navigator to create the map controller with yet")

        manager.attach(navigator)

        XCTAssertNotNil(manager.mapController)
        XCTAssertEqual(navNavigator.descriptorsCacheControllerCreationCount, 1)
        XCTAssertEqual(navNavigator.passedDescriptors?.count, 1)
    }

    @MainActor
    func testAttachSameNavigatorTwiceCreatesControllersOnce() {
        let manager = PredictiveCacheManager(predictiveCacheOptions: predictiveCacheConfig, tileStore: tileStore)
        manager.updateMapControllers(mapView: mapView)
        manager.attach(navigator)
        let navigationController = manager.navigationController

        manager.attach(navigator)

        XCTAssertEqual(navNavigator.descriptorsCacheControllerCreationCount, 2, "Map and search controllers")
        XCTAssertTrue(manager.navigationController === navigationController)
    }
}
