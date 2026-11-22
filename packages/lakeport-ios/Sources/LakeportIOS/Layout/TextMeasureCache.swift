import Foundation

/// Bounded O(1) least-recently-used map with hit / miss / eviction counters (pure; shared by the CoreText-backed
/// UIKit and AppKit text measurers and unit-testable on any platform).
public final class LruCache<Key: Hashable, Value> {
    private final class Entry {
        let key: Key
        var value: Value
        weak var prev: Entry?
        var next: Entry?

        init(key: Key, value: Value) {
            self.key = key
            self.value = value
        }
    }

    public let capacity: Int
    public private(set) var hits: Int = 0
    public private(set) var misses: Int = 0
    public private(set) var evictions: Int = 0
    private var map: [Key: Entry] = [:]
    private var head: Entry?
    private var tail: Entry?

    public init(capacity: Int) {
        self.capacity = Swift.max(1, capacity)
        map.reserveCapacity(Swift.min(self.capacity, 4096))
    }

    public var count: Int { map.count }

    /// Hit ratio in `0...1` (`0` before the first lookup).
    public var hitRate: Double {
        let total = hits + misses
        return total == 0 ? 0 : Double(hits) / Double(total)
    }

    /// Looks `key` up, counting a hit (and promoting it to most-recently-used) or a miss.
    public func get(_ key: Key) -> Value? {
        guard let e = map[key] else {
            misses += 1
            return nil
        }
        hits += 1
        moveToFront(e)
        return e.value
    }

    /// Peeks without touching counters or recency.
    public func peek(_ key: Key) -> Value? {
        map[key]?.value
    }

    public func put(_ key: Key, _ value: Value) {
        if let e = map[key] {
            e.value = value
            moveToFront(e)
            return
        }
        let e = Entry(key: key, value: value)
        map[key] = e
        insertAtFront(e)
        while map.count > capacity, let oldest = tail {
            unlink(oldest)
            map.removeValue(forKey: oldest.key)
            evictions += 1
        }
    }

    /// Keys from most- to least-recently used (diagnostics / tests).
    public func keysByRecency() -> [Key] {
        var out: [Key] = []
        out.reserveCapacity(map.count)
        var cur = head
        while let e = cur {
            out.append(e.key)
            cur = e.next
        }
        return out
    }

    public func removeAll(resetCounters: Bool = false) {
        var cur = head
        while let e = cur {
            cur = e.next
            e.prev = nil
            e.next = nil
        }
        map.removeAll(keepingCapacity: true)
        head = nil
        tail = nil
        if resetCounters {
            hits = 0
            misses = 0
            evictions = 0
        }
    }

    private func moveToFront(_ e: Entry) {
        guard head !== e else { return }
        unlink(e)
        insertAtFront(e)
    }

    private func insertAtFront(_ e: Entry) {
        e.prev = nil
        e.next = head
        head?.prev = e
        head = e
        if tail == nil { tail = e }
    }

    private func unlink(_ e: Entry) {
        let p = e.prev
        let n = e.next
        if let p = p { p.next = n } else { head = n }
        if let n = n { n.prev = p } else { tail = p }
        e.prev = nil
        e.next = nil
    }
}

/// Shared text-measurement cache key: the contract key `(text, fontFamily, fontSize, fontWeight, letterSpacing,
/// maxWidthBucket)` plus the extra discriminators that also change CoreText results (italic, used line height,
/// white-space, max lines, and a measurement kind so min-content widths share the same bounded cache).
public struct TextMeasureKey: Hashable, Sendable {
    public static let KIND_MEASURE: UInt8 = 0
    public static let KIND_MIN_CONTENT: UInt8 = 1

    public let text: String
    public let fontFamily: String
    public let fontSizeBits: UInt32
    public let fontWeight: Int
    public let letterSpacingBits: UInt32
    public let wordSpacingBits: UInt32
    public let maxWidthBucketBits: UInt32
    public let italic: Bool
    public let lineHeightBits: UInt32
    public let whiteSpace: Int
    public let maxLines: Int
    public let kind: UInt8

    public init(
        text: String,
        fontFamily: String,
        fontSize: Float,
        fontWeight: Int,
        letterSpacing: Float,
        wordSpacing: Float = 0,
        maxWidthBucket: Float,
        italic: Bool,
        lineHeight: Float,
        whiteSpace: Int,
        maxLines: Int,
        kind: UInt8 = TextMeasureKey.KIND_MEASURE
    ) {
        self.text = text
        self.fontFamily = fontFamily
        self.fontSizeBits = (fontSize == 0 ? 0 : fontSize).bitPattern
        self.fontWeight = fontWeight
        self.letterSpacingBits = (letterSpacing == 0 ? 0 : letterSpacing).bitPattern
        self.wordSpacingBits = (wordSpacing == 0 ? 0 : wordSpacing).bitPattern
        self.maxWidthBucketBits = maxWidthBucket.bitPattern
        self.italic = italic
        self.lineHeightBits = (lineHeight == 0 ? 0 : lineHeight).bitPattern
        self.whiteSpace = whiteSpace
        self.maxLines = maxLines
        self.kind = kind
    }

    /// `round(maxWidth * 4) / 4` (quarter-pixel buckets); `+infinity` for unconstrained / NaN / infinite widths.
    public static func bucket(_ maxWidth: Float) -> Float {
        if maxWidth.isNaN || maxWidth.isInfinite { return .infinity }
        let b = (maxWidth * 4).rounded() / 4
        return b == 0 ? 0 : b
    }
}

/// The bounded text cache used by `UIKitTextMeasurer` / `AppKitTextMeasurer` (2,048 entries by contract).
public final class TextMeasureCache {
    public static let defaultCapacity = 2048

    public let lru: LruCache<TextMeasureKey, TextMeasurementSize>

    public init(capacity: Int = TextMeasureCache.defaultCapacity) {
        lru = LruCache(capacity: capacity)
    }

    public var capacity: Int { lru.capacity }
    public var count: Int { lru.count }
    public var hits: Int { lru.hits }
    public var misses: Int { lru.misses }
    public var evictions: Int { lru.evictions }

    public func get(_ key: TextMeasureKey) -> TextMeasurementSize? { lru.get(key) }
    public func put(_ key: TextMeasureKey, _ value: TextMeasurementSize) { lru.put(key, value) }
    public func clear() { lru.removeAll() }
}
