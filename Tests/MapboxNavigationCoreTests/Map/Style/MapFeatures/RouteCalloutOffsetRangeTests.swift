@testable import MapboxNavigationCore
import XCTest

final class RouteCalloutOffsetRangeTests: XCTestCase {
    // MARK: Route preview

    func testPreviewRangeWhenForkIsNotFound() {
        assertRange(0.0.previewCalloutOffsetRange, equals: 0.01...0.8)
    }

    func testPreviewRangeWhenForkIsBefore80Percent() {
        assertRange(0.3.previewCalloutOffsetRange, equals: 0.31...0.8)
    }

    func testPreviewRangeWhenForkIsJustBefore80Percent() {
        assertRange(0.79.previewCalloutOffsetRange, equals: 0.8...0.81)
    }

    func testPreviewRangeWhenForkIsAfter80Percent() {
        assertRange(0.85.previewCalloutOffsetRange, equals: 0.86...0.87)
    }

    func testPreviewRangeWhenForkIsCloseToEndOfRoute() {
        assertRange(0.995.previewCalloutOffsetRange, equals: 0.99...1.0)
    }

    func testPreviewRangeWhenForkIsAtEndOfRoute() {
        assertRange(1.0.previewCalloutOffsetRange, equals: 0.99...1.0)
    }

    // MARK: Active guidance

    func testActiveGuidanceRangeWhenForkIsNotFound() {
        assertRange(0.0.activeGuidanceCalloutOffsetRange, equals: 0.01...0.05)
    }

    func testActiveGuidanceRangeWhenForkIsInTheMiddle() {
        assertRange(0.3.activeGuidanceCalloutOffsetRange, equals: 0.31...0.35)
    }

    func testActiveGuidanceRangeWhenForkIsCloseToEndOfRoute() {
        assertRange(0.98.activeGuidanceCalloutOffsetRange, equals: 0.99...1.0)
    }

    func testActiveGuidanceRangeWhenForkIsAtEndOfRoute() {
        assertRange(1.0.activeGuidanceCalloutOffsetRange, equals: 0.99...1.0)
    }

    // MARK: Invariants

    func testRangesStayWithinRouteAndAreNotEmpty() {
        for step in 0...1000 {
            let fork = Double(step) / 1000
            for range in [fork.previewCalloutOffsetRange, fork.activeGuidanceCalloutOffsetRange] {
                XCTAssertGreaterThanOrEqual(range.lowerBound, 0, "fork: \(fork)")
                XCTAssertLessThanOrEqual(range.upperBound, 1, "fork: \(fork)")
                XCTAssertGreaterThanOrEqual(
                    range.upperBound - range.lowerBound,
                    0.01 - Self.accuracy,
                    "fork: \(fork)"
                )
            }
        }
    }

    func testRangesStartPastForkUnlessForkIsAtEndOfRoute() {
        for step in 0...980 {
            let fork = Double(step) / 1000
            XCTAssertGreaterThan(fork.previewCalloutOffsetRange.lowerBound, fork, "fork: \(fork)")
            XCTAssertGreaterThan(fork.activeGuidanceCalloutOffsetRange.lowerBound, fork, "fork: \(fork)")
        }
    }

    // MARK: Helpers

    private static let accuracy = 1e-9

    private func assertRange(
        _ range: ClosedRange<Double>,
        equals expected: ClosedRange<Double>,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(range.lowerBound, expected.lowerBound, accuracy: Self.accuracy, file: file, line: line)
        XCTAssertEqual(range.upperBound, expected.upperBound, accuracy: Self.accuracy, file: file, line: line)
    }
}
