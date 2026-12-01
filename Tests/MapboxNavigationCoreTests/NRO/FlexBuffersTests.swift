#if canImport(_MapboxDirectionsNRO)
import _MapboxDirectionsNRO
import Turf
import XCTest

final class FlexBuffersTests: XCTestCase {
    /// `{"a": 1, "b": "hi"}`, one-byte widths.
    private let map: [UInt8] = [
        97, 0, 98, 0, 2, 104, 105, 0, 2, 9, 8, 2, 1, 2, 1, 10, 4, 20, 4, 36, 1,
    ]

    func testDecodesMap() {
        XCTAssertEqual(FlexBuffers.jsonObject(map), ["a": .number(1), "b": .string("hi")])
    }

    func testEmptyBytesDecodeToEmptyObject() {
        XCTAssertEqual(FlexBuffers.jsonObject([]), [:])
    }

    func testMalformedBytesDecodeToNil() {
        XCTAssertNil(FlexBuffers.jsonObject([1, 2, 3]))
        XCTAssertNil(FlexBuffers.jsonObject(Array(map.dropFirst(5))))
    }

    func testExcludesAndMergesKeys() {
        let object = FlexBuffers.jsonObject(map, excluding: ["a"], adding: ["b": .boolean(true), "c": nil])
        XCTAssertEqual(object?.count, 2)
        XCTAssertEqual(object?["b"], .some(.boolean(true)))
        XCTAssertTrue(object?.keys.contains("c") == true)
    }

    func testReadsRawString() {
        XCTAssertEqual(FlexBuffers.string(forKey: "b", in: map), "hi")
        XCTAssertNil(FlexBuffers.string(forKey: "a", in: map))
        XCTAssertNil(FlexBuffers.string(forKey: "missing", in: map))
    }
}
#endif
