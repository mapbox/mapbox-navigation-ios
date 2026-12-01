#if canImport(MapboxNavigationNative)
import Foundation
import MapboxNavigationNative

/// A read-only view of a Navigation Native route object (NRO) flatbuffer.
public final class NROBuffer: @unchecked Sendable {
    /// Keeps the bytes alive; its deallocator holds the native reference to them.
    private let owner: NSData
    private let buffer: ByteBuffer

    public let root: NRODirectionsRouteContext

    /// Same owner means the same bytes, so tables at equal offsets are equal.
    public func isSameBuffer(as other: NROBuffer) -> Bool {
        owner === other.owner
    }

    public var byteCount: Int { owner.length }

    /// Returns `nil` for empty data.
    public init?(data: NSData) {
        guard data.length > 0 else { return nil }
        self.owner = data
        // The bytes are never written through this pointer; `assumingMemoryBound` just requires a mutable one.
        // Unaligned reads are allowed because the alignment of foreign memory is not ours to guarantee.
        var buffer = ByteBuffer(
            assumingMemoryBound: UnsafeMutableRawPointer(mutating: data.bytes),
            capacity: data.length,
            allowReadingUnalignedBuffers: true
        )
        self.buffer = buffer
        self.root = getRoot(byteBuffer: &buffer)
    }

    public func verifiedRoot() throws -> NRODirectionsRouteContext {
        var copy = buffer
        return try getCheckedRoot(byteBuffer: &copy)
    }
}
#endif
