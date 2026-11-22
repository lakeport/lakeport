import Foundation

/// Pure layout tree node (UIKit-independent). Inputs: computed style, content, and children in document order.
/// Outputs (pt == CSS px): border box relative to `hostParent`'s border-box origin, absolute viewport coordinates,
/// host-view assignment (in-flow children stay in their parent; `position: absolute` moves to its containing block;
/// `position: fixed` moves to the viewport overlay layer), and scroll extents.
public final class LayoutNode: CustomStringConvertible {
    public static let BOX = 0
    public static let TEXT = 1
    public static let BUTTON = 2
    public static let INPUT = 3

    public let id: Int64
    public var kind: Int
    public var style: ComputedStyle!
    public var text: String = ""
    public var placeholder: String = ""
    public var multiline: Bool = false
    /// Inline error line rendered under an input (`nil` = none).
    public var errorText: String? = nil
    public weak var parent: LayoutNode?
    public var children: [LayoutNode] = []
    /// Platform handle (UIKit view binding); never read by the layout engine.
    public var host: AnyObject? = nil

    // MARK: - Layout Outputs

    public var laidOut: Bool = false
    public var x: Float = 0
    public var y: Float = 0
    public var width: Float = 0
    public var height: Float = 0
    public var absX: Float = 0
    public var absY: Float = 0
    public weak var hostParent: LayoutNode? = nil
    public var fixedLayer: Bool = false
    /// Children hosted by this node's view, in paint order (`z-index`, then tree order).
    public var hostChildren: [LayoutNode] = []
    public var scrollX: Bool = false
    public var scrollY: Bool = false
    /// Scrollable padding-box extent when `scrollX` / `scrollY`.
    public var scrollWidth: Float = 0
    public var scrollHeight: Float = 0
    /// Height of the inline error line included in `height` (inputs).
    public var errorHeight: Float = 0
    /// Used content-box geometry (border + padding offsets).
    public var padTop: Float = 0
    public var padRight: Float = 0
    public var padBottom: Float = 0
    public var padLeft: Float = 0

    var treeOrder: Int = 0

    // MARK: - Per-Pass Caches

    var minContent: Float = .nan
    var maxContent: Float = .nan
    var minContentSize: Float = .nan
    private var cacheKeys: [Float] = Array(repeating: 0, count: 32)
    private var cacheVals: [Float] = Array(repeating: 0, count: 8)
    private var cacheSize: Int = 0
    private var cacheNext: Int = 0

    public init(id: Int64, kind: Int) {
        self.id = id
        self.kind = kind
    }

    public convenience init(_ id: Int64, _ kind: Int) {
        self.init(id: id, kind: kind)
    }

    @discardableResult
    public func add(_ child: LayoutNode) -> LayoutNode {
        child.parent = self
        children.append(child)
        return child
    }

    func resetPass() {
        laidOut = false
        x = 0
        y = 0
        width = 0
        height = 0
        absX = 0
        absY = 0
        hostParent = nil
        fixedLayer = false
        hostChildren.removeAll(keepingCapacity: true)
        scrollX = false
        scrollY = false
        scrollWidth = 0
        scrollHeight = 0
        errorHeight = 0
        padTop = 0
        padRight = 0
        padBottom = 0
        padLeft = 0
        minContent = .nan
        maxContent = .nan
        minContentSize = .nan
        cacheSize = 0
        cacheNext = 0
    }

    func cached(_ w: Float, _ h: Float, _ cbW: Float, _ cbH: Float) -> Float {
        for i in 0..<cacheSize {
            let k = 4 * i
            if Self.same(cacheKeys[k], w)
                && Self.same(cacheKeys[k + 1], h)
                && Self.same(cacheKeys[k + 2], cbW)
                && Self.same(cacheKeys[k + 3], cbH) {
                return cacheVals[i]
            }
        }
        return .nan
    }

    func cache(_ w: Float, _ h: Float, _ cbW: Float, _ cbH: Float, _ v: Float) {
        let i = cacheNext
        cacheNext = (cacheNext + 1) % cacheVals.count
        if cacheSize < cacheVals.count { cacheSize += 1 }
        let k = 4 * i
        cacheKeys[k] = w
        cacheKeys[k + 1] = h
        cacheKeys[k + 2] = cbW
        cacheKeys[k + 3] = cbH
        cacheVals[i] = v
    }

    private static func same(_ a: Float, _ b: Float) -> Bool {
        a == b || (a.isNaN && b.isNaN)
    }

    public func displayed() -> Bool {
        style != nil && !style.isNone() && !style.isContents()
    }

    /// Pre-order walk of displayed nodes.
    public func collect(_ out: inout [LayoutNode]) {
        out.append(self)
        for c in children where c.displayed() {
            c.collect(&out)
        }
    }

    public var description: String {
        "#\(id)[\(x),\(y) \(width)x\(height) abs \(absX),\(absY)]"
    }
}
