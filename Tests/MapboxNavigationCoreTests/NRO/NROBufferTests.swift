#if canImport(_MapboxDirectionsNRO)
import _MapboxDirectionsNRO
import MapboxNavigationNative
import XCTest

final class NROBufferTests: XCTestCase {
    private func makeData(hash: UInt64) -> NSData {
        var builder = FlatBufferBuilder()
        // Built by hand: the generated `create` requires `code` and `route`, which these tests don't read.
        let start = NRODirectionsRouteContext.startDirectionsRouteContext(&builder)
        NRODirectionsRouteContext.add(hash: hash, &builder)
        builder.finish(offset: Offset(offset: builder.endTable(at: start)))
        return Data(builder.sizedByteArray) as NSData
    }

    func testReadsRootWithoutCopy() {
        let data = makeData(hash: 42)
        let buffer = NROBuffer(data: data)
        XCTAssertEqual(buffer?.root.hash, 42)
        XCTAssertEqual(buffer?.byteCount, data.length)
    }

    func testEmptyDataIsRejected() {
        XCTAssertNil(NROBuffer(data: NSData()))
    }

    func testIdentity() {
        let data = makeData(hash: 1)
        let first = NROBuffer(data: data)!
        XCTAssertTrue(first.isSameBuffer(as: NROBuffer(data: data)!))
        XCTAssertFalse(first.isSameBuffer(as: NROBuffer(data: makeData(hash: 1))!))
    }
}
#endif
