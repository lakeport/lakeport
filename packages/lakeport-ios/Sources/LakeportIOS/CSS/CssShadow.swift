import Foundation

public typealias BoxShadow = CssShadow

/// One `box-shadow` layer (in points).
public struct CssShadow: Equatable, Sendable {
    public let offsetX: Float
    public let offsetY: Float
    public let blur: Float
    public let spread: Float
    public let color: UInt32
    public let inset: Bool
    let isCurrentColor: Bool

    public init(
        offsetX: Float,
        offsetY: Float,
        blur: Float,
        spread: Float,
        color: UInt32,
        inset: Bool
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.blur = blur
        self.spread = spread
        self.color = color
        self.inset = inset
        self.isCurrentColor = false
    }

    init(
        offsetX: Float,
        offsetY: Float,
        blur: Float,
        spread: Float,
        color: UInt32,
        inset: Bool,
        isCurrentColor: Bool
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.blur = blur
        self.spread = spread
        self.color = color
        self.inset = inset
        self.isCurrentColor = isCurrentColor
    }

    func withCurrentColor(_ current: UInt32) -> CssShadow {
        if !isCurrentColor { return self }
        return CssShadow(
            offsetX: offsetX,
            offsetY: offsetY,
            blur: blur,
            spread: spread,
            color: current,
            inset: inset,
            isCurrentColor: false
        )
    }

    /// `none` -> empty list; `nil` if invalid. Default color is `currentColor`.
    public static func parseList(_ raw: String, _ c: CssParse.UnitContext = .NEUTRAL) -> [CssShadow]? {
        let v = CssParse.trim(raw)
        if CssParse.lower(v) == "none" { return [] }
        var out: [CssShadow] = []
        for layer in CssParse.splitTopLevel(v, 0x2C) {
            var inset = false
            var colorVal = CssColor.CURRENT
            var colorSet = false
            var lens: [Float] = []
            for t in CssParse.splitSpaces(layer) {
                if CssParse.lower(t) == "inset" {
                    if inset { return nil }
                    inset = true
                    continue
                }
                if let l = CssParse.length(t, c, allowPercent: false, allowNegative: true), l.isAbsolute {
                    lens.append(l.resolve(0))
                    continue
                }
                let col = CssColor.parse(t)
                if col == CssColor.INVALID || colorSet { return nil }
                colorVal = col
                colorSet = true
            }
            if lens.count < 2 || lens.count > 4 { return nil }
            let blur = lens.count > 2 ? lens[2] : 0
            let spread = lens.count > 3 ? lens[3] : 0
            if blur < 0 { return nil }
            let isCur = CssColor.isCurrent(colorVal)
            let argb = isCur ? UInt32(0) : CssColor.argb(colorVal)
            out.append(
                CssShadow(
                    offsetX: lens[0],
                    offsetY: lens[1],
                    blur: blur,
                    spread: spread,
                    color: argb,
                    inset: inset,
                    isCurrentColor: isCur
                )
            )
        }
        return out
    }

    public static func elevationDp(_ layers: [CssShadow]) -> Float {
        var e: Float = 0
        for s in layers {
            if s.inset || (s.color >> 24) == 0 { continue }
            e = Swift.max(e, (Swift.max(0, s.offsetY) + s.blur / 2.0 + Swift.max(0, s.spread)) / 2.0)
        }
        return Swift.min(24.0, e)
    }

    public static func shadowColor(_ layers: [CssShadow]) -> UInt32 {
        var best: UInt32 = 0
        var bestAlpha: Int = -1
        for s in layers where !s.inset {
            let a = Int((s.color >> 24) & 0xFF)
            if a > bestAlpha {
                bestAlpha = a
                best = s.color
            }
        }
        return best
    }
}
