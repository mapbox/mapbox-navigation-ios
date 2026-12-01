#if canImport(MapboxNavigationNative)
import Foundation
import Turf

/// Minimal read-only FlexBuffers decoder.
///
/// It covers what `unrecognized_properties` contains: a map of null, bool, int, uint, float, string, vector and
/// map values. Typed vectors are decoded too, so the reader does not break if the writer starts using them.
public enum FlexBuffers {
    /// Decodes the root map of `bytes`. Returns `nil` if `bytes` are not a valid FlexBuffer map.
    /// Empty `bytes` decode to an empty object: tables without unrecognized properties have no field.
    ///
    /// - Parameters:
    ///   - excluding: Keys to drop, e.g. the raw strings of unknown enum values.
    ///   - adding: Entries merged over the decoded ones, for schema fields that the JSON path keeps as foreign
    ///     members.
    public static func jsonObject(
        _ bytes: [UInt8],
        excluding excluded: Set<String> = [],
        adding extra: JSONObject = [:]
    ) -> JSONObject? {
        var result = JSONObject()
        if !bytes.isEmpty {
            let decoded: JSONObject? = bytes.withUnsafeBufferPointer { pointer in
                guard let reader = Reader(pointer), let root = try? reader.root(),
                      case .map = root.type
                else { return nil }
                return try? reader.object(root)
            }
            guard let decoded else { return nil }
            result = decoded
        }
        for key in excluded {
            result.removeValue(forKey: key)
        }
        result.merge(extra) { _, new in new }
        return result
    }

    /// The string stored under `key` in the root map, or `nil` if it is absent or not a string.
    public static func string(forKey key: String, in bytes: [UInt8]) -> String? {
        guard !bytes.isEmpty else { return nil }
        return bytes.withUnsafeBufferPointer { pointer -> String? in
            guard let reader = Reader(pointer), let root = try? reader.root(), case .map = root.type,
                  let value = try? reader.value(forKey: key, in: root),
                  case .string = value.type
            else { return nil }
            return try? reader.string(value)
        }
    }
}

private enum FlexError: Error {
    case outOfBounds
    case unsupported
    case notAMap
}

private enum FlexType {
    case null, int, uint, float, key, string
    case indirectInt, indirectUInt, indirectFloat
    case map, vector
    case typedVector(element: Element)
    case bool
    case unsupported

    enum Element { case int, uint, float, key, bool }

    init(raw: UInt8) {
        switch raw {
        case 0: self = .null
        case 1: self = .int
        case 2: self = .uint
        case 3: self = .float
        case 4: self = .key
        case 5: self = .string
        case 6: self = .indirectInt
        case 7: self = .indirectUInt
        case 8: self = .indirectFloat
        case 9: self = .map
        case 10: self = .vector
        case 11: self = .typedVector(element: .int)
        case 12: self = .typedVector(element: .uint)
        case 13: self = .typedVector(element: .float)
        case 14: self = .typedVector(element: .key)
        case 26: self = .bool
        case 36: self = .typedVector(element: .bool)
        default: self = .unsupported
        }
    }
}

/// A value slot: where its bytes are, how wide the slot is and what it holds.
private struct Ref {
    /// Position of the slot, which holds either the inline value or an offset to it.
    var position: Int
    var parentWidth: Int
    var childWidth: Int
    var type: FlexType
}

private struct Reader {
    let bytes: UnsafeBufferPointer<UInt8>

    init?(_ bytes: UnsafeBufferPointer<UInt8>) {
        guard bytes.count >= 3 else { return nil }
        self.bytes = bytes
    }

    func root() throws -> Ref {
        let width = Int(bytes[bytes.count - 1])
        let packed = bytes[bytes.count - 2]
        guard [1, 2, 4, 8].contains(width), bytes.count >= 2 + width else { throw FlexError.outOfBounds }
        return Ref(
            position: bytes.count - 2 - width,
            parentWidth: width,
            childWidth: 1 << Int(packed & 3),
            type: FlexType(raw: packed >> 2)
        )
    }

    func uint(at position: Int, width: Int) throws -> UInt64 {
        guard position >= 0, position + width <= bytes.count else { throw FlexError.outOfBounds }
        var result: UInt64 = 0
        for index in 0..<width {
            result |= UInt64(bytes[position + index]) << UInt64(8 * index)
        }
        return result
    }

    func int(at position: Int, width: Int) throws -> Int64 {
        let raw = try uint(at: position, width: width)
        let shift = UInt64(64 - 8 * width)
        return Int64(bitPattern: raw << shift) >> Int64(shift)
    }

    func float(at position: Int, width: Int) throws -> Double {
        let raw = try uint(at: position, width: width)
        switch width {
        case 4: return Double(Float(bitPattern: UInt32(raw)))
        case 8: return Double(bitPattern: raw)
        default: throw FlexError.unsupported
        }
    }

    /// Position of the data a non-inline slot points to.
    func target(_ ref: Ref) throws -> Int {
        let offset = try uint(at: ref.position, width: ref.parentWidth)
        guard offset <= UInt64(ref.position) else { throw FlexError.outOfBounds }
        return ref.position - Int(offset)
    }

    func count(ofDataAt position: Int, width: Int) throws -> Int {
        let size = try uint(at: position - width, width: width)
        guard size <= UInt64(bytes.count) else { throw FlexError.outOfBounds }
        return Int(size)
    }

    func string(_ ref: Ref) throws -> String {
        let start = try target(ref)
        switch ref.type {
        case .string:
            let size = try count(ofDataAt: start, width: ref.childWidth)
            guard start + size <= bytes.count else { throw FlexError.outOfBounds }
            return String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<start + size]), as: UTF8.self)
        case .key:
            return try cString(at: start)
        default:
            throw FlexError.unsupported
        }
    }

    func cString(at start: Int) throws -> String {
        guard start >= 0, start < bytes.count else { throw FlexError.outOfBounds }
        var end = start
        while end < bytes.count, bytes[end] != 0 {
            end += 1
        }
        guard end < bytes.count else { throw FlexError.outOfBounds }
        return String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
    }

    func json(_ ref: Ref) throws -> JSONValue? {
        switch ref.type {
        case .null:
            return nil
        case .bool:
            return try .boolean(uint(at: ref.position, width: ref.parentWidth) != 0)
        case .int:
            return try .number(Double(int(at: ref.position, width: ref.parentWidth)))
        case .uint:
            return try .number(Double(uint(at: ref.position, width: ref.parentWidth)))
        case .float:
            return try .number(float(at: ref.position, width: ref.parentWidth))
        case .indirectInt:
            return try .number(Double(int(at: target(ref), width: ref.childWidth)))
        case .indirectUInt:
            return try .number(Double(uint(at: target(ref), width: ref.childWidth)))
        case .indirectFloat:
            return try .number(float(at: target(ref), width: ref.childWidth))
        case .string, .key:
            return try .string(string(ref))
        case .map:
            return try .object(object(ref))
        case .vector:
            return try .array(array(ref))
        case .typedVector(let element):
            return try .array(typedArray(ref, element: element))
        case .unsupported:
            throw FlexError.unsupported
        }
    }

    func array(_ ref: Ref) throws -> [JSONValue?] {
        let start = try target(ref)
        let size = try count(ofDataAt: start, width: ref.childWidth)
        guard start + size * ref.childWidth + size <= bytes.count else { throw FlexError.outOfBounds }
        return try (0..<size).map { index in
            try json(element(of: start, at: index, size: size, width: ref.childWidth))
        }
    }

    /// Element `index` of an untyped vector whose data starts at `start`; the types follow the elements.
    func element(of start: Int, at index: Int, size: Int, width: Int) throws -> Ref {
        let packed = bytes[start + size * width + index]
        return Ref(
            position: start + index * width,
            parentWidth: width,
            childWidth: 1 << Int(packed & 3),
            type: FlexType(raw: packed >> 2)
        )
    }

    func typedArray(_ ref: Ref, element: FlexType.Element) throws -> [JSONValue?] {
        let start = try target(ref)
        let size = try count(ofDataAt: start, width: ref.childWidth)
        let width = ref.childWidth
        guard start + size * width <= bytes.count else { throw FlexError.outOfBounds }
        return try (0..<size).map { index in
            let position = start + index * width
            switch element {
            case .int: return try .number(Double(int(at: position, width: width)))
            case .uint: return try .number(Double(uint(at: position, width: width)))
            case .float: return try .number(float(at: position, width: width))
            case .bool: return try .boolean(uint(at: position, width: width) != 0)
            case .key:
                return try .string(string(Ref(position: position, parentWidth: width, childWidth: 1, type: .key)))
            }
        }
    }

    /// Keys of a map: a typed key vector located before the values vector.
    func keys(ofMapAt start: Int, width: Int) throws -> [String] {
        let size = try count(ofDataAt: start, width: width)
        let keysSlot = start - 3 * width
        let keysWidth = try Int(uint(at: start - 2 * width, width: width))
        guard [1, 2, 4, 8].contains(keysWidth) else { throw FlexError.unsupported }
        let keysStart = try keysSlot - Int(uint(at: keysSlot, width: width))
        guard keysStart >= 0, keysStart + size * keysWidth <= bytes.count else { throw FlexError.outOfBounds }
        return try (0..<size).map { index in
            try string(Ref(position: keysStart + index * keysWidth, parentWidth: keysWidth, childWidth: 1, type: .key))
        }
    }

    func object(_ ref: Ref) throws -> JSONObject {
        guard case .map = ref.type else { throw FlexError.notAMap }
        let start = try target(ref)
        let keys = try keys(ofMapAt: start, width: ref.childWidth)
        guard start + keys.count * ref.childWidth + keys.count <= bytes.count else { throw FlexError.outOfBounds }
        var result = JSONObject(minimumCapacity: keys.count)
        for (index, key) in keys.enumerated() {
            let valueRef = try element(of: start, at: index, size: keys.count, width: ref.childWidth)
            // `updateValue` keeps JSON null as an explicit `nil` entry, as `Decodable` foreign members do.
            try result.updateValue(json(valueRef), forKey: key)
        }
        return result
    }

    func value(forKey key: String, in map: Ref) throws -> Ref? {
        let start = try target(map)
        let keys = try keys(ofMapAt: start, width: map.childWidth)
        guard let index = keys.firstIndex(of: key) else { return nil }
        guard start + keys.count * map.childWidth + keys.count <= bytes.count else { throw FlexError.outOfBounds }
        return try element(of: start, at: index, size: keys.count, width: map.childWidth)
    }
}
#endif
