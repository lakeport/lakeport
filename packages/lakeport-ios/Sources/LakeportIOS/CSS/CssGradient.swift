import Foundation

/// `linear-gradient(...)` / `radial-gradient(...)` background images.
public struct CssGradient: Equatable, Sendable {
    public static let LINEAR: Int = 0
    public static let RADIAL: Int = 1

    public struct Stop: Equatable, Sendable {
        public let color: UInt32
        public let position: Float?

        public init(color: UInt32, position: Float? = nil) {
            self.color = color
            self.position = position
        }
    }

    public let radial: Bool
    public let angleDeg: Float
    public let stops: [Stop]

    // Corner direction for diagonal `to <side> <side>` gradients (-1 / 0 / 1), radial center, and raw length / currentColor flags.
    public let cornerX: Int
    public let cornerY: Int
    public let centerX: Float
    public let centerY: Float
    let rawPositions: [CssLength?]
    let currentColorFlags: [Bool]

    public init(radial: Bool, angleDeg: Float, stops: [Stop], centerX: Float = 0.5, centerY: Float = 0.5) {
        self.radial = radial
        self.angleDeg = angleDeg
        self.stops = stops
        self.cornerX = 0
        self.cornerY = 0
        self.centerX = centerX
        self.centerY = centerY
        self.rawPositions = stops.map { st in
            guard let p = st.position else { return nil }
            return CssLength.percent(p * 100.0)
        }
        self.currentColorFlags = Array(repeating: false, count: stops.count)
    }

    init(
        radial: Bool,
        angleDeg: Float,
        stops: [Stop],
        cornerX: Int,
        cornerY: Int,
        centerX: Float = 0.5,
        centerY: Float = 0.5,
        rawPositions: [CssLength?],
        currentColorFlags: [Bool]
    ) {
        self.radial = radial
        self.angleDeg = angleDeg
        self.stops = stops
        self.cornerX = cornerX
        self.cornerY = cornerY
        self.centerX = centerX
        self.centerY = centerY
        self.rawPositions = rawPositions
        self.currentColorFlags = currentColorFlags
    }

    public static func == (lhs: CssGradient, rhs: CssGradient) -> Bool {
        lhs.radial == rhs.radial
            && lhs.angleDeg == rhs.angleDeg
            && lhs.stops == rhs.stops
            && lhs.cornerX == rhs.cornerX
            && lhs.cornerY == rhs.cornerY
            && lhs.centerX == rhs.centerX
            && lhs.centerY == rhs.centerY
            && lhs.rawPositions == rhs.rawPositions
            && lhs.currentColorFlags == rhs.currentColorFlags
    }

    public var type: Int { radial ? CssGradient.RADIAL : CssGradient.LINEAR }

    public func withCurrentColor(_ current: UInt32) -> CssGradient {
        if !currentColorFlags.contains(true) { return self }
        var nextStops: [Stop] = []
        nextStops.reserveCapacity(stops.count)
        for i in 0..<stops.count {
            let c = currentColorFlags[i] ? current : stops[i].color
            nextStops.append(Stop(color: c, position: stops[i].position))
        }
        return CssGradient(
            radial: radial,
            angleDeg: angleDeg,
            stops: nextStops,
            cornerX: cornerX,
            cornerY: cornerY,
            centerX: centerX,
            centerY: centerY,
            rawPositions: rawPositions,
            currentColorFlags: Array(repeating: false, count: stops.count)
        )
    }

    /// Effective angle in degrees for a box of `w x h` pt (resolves diagonal corner keywords).
    public func angleFor(_ w: Float, _ h: Float) -> Float {
        if cornerX == 0 && cornerY == 0 { return angleDeg }
        if cornerX == 0 { return cornerY < 0 ? 0 : 180 }
        if cornerY == 0 { return cornerX > 0 ? 90 : 270 }
        let a = Float(atan2(Double(h), Double(w)) * 180.0 / Double.pi)
        if cornerX > 0 && cornerY < 0 { return a }
        if cornerX > 0 { return 180.0 - a }
        if cornerY < 0 { return 360.0 - a }
        return 180.0 + a
    }

    /// Stop offsets `0..1` for a gradient line of `lineLength` pt (CSS Images 3 §3.5.3 fix-up).
    public func offsets(_ lineLength: Float = 100.0) -> [Float] {
        let n = stops.count
        if n == 0 { return [] }
        var p = Array(repeating: Float(0), count: n)
        var set = Array(repeating: false, count: n)
        for i in 0..<n {
            if let l = (i < rawPositions.count ? rawPositions[i] : nil) {
                let v = l.resolve(lineLength)
                if !v.isNaN && lineLength > 0 {
                    p[i] = v / lineLength
                    set[i] = true
                }
            } else if let pos = stops[i].position {
                p[i] = pos
                set[i] = true
            }
        }
        if !set[0] {
            p[0] = 0
            set[0] = true
        }
        if !set[n - 1] {
            var maxVal: Float = 0
            for i in 0..<n where set[i] { maxVal = Swift.max(maxVal, p[i]) }
            p[n - 1] = Swift.max(1.0, maxVal)
            set[n - 1] = true
        }
        var run = p[0]
        for i in 1..<n where set[i] {
            if p[i] < run { p[i] = run }
            run = p[i]
        }
        var i = 1
        while i < n {
            if set[i] {
                i += 1
                continue
            }
            var j = i
            while !set[j] { j += 1 }
            let a = p[i - 1]
            let b = p[j]
            let span = Float(j - i + 1)
            for k in i..<j {
                p[k] = a + (b - a) * Float(k - i + 1) / span
            }
            i = j
        }
        return p
    }

    public static func parse(_ tok: String, _ c: CssParse.UnitContext = .NEUTRAL) -> CssGradient? {
        guard let fn = CssParse.functionName(tok),
              fn == "linear-gradient" || fn == "radial-gradient" else {
            return nil
        }
        let args = CssParse.splitTopLevel(CssParse.functionArgs(tok), 0x2C)
        if args.isEmpty { return nil }
        let isRadial = (fn == "radial-gradient")
        var angle: Float = 180.0
        var cx = 0
        var cy = 0
        var first = 0
        let head = CssParse.lower(args[0])
        var radCenterX: Float = 0.5
        var radCenterY: Float = 0.5
        if !isRadial {
            let a = CssParse.angleDeg(head)
            if !a.isNaN, let b0 = head.utf8.first, !CssParse.isASCIILetter(b0) {
                angle = a
                first = 1
            } else if head.hasPrefix("to ") {
                let dir = String(head.dropFirst(3))
                for w in CssParse.splitSpaces(dir) {
                    if w == "left" { cx = -1 }
                    else if w == "right" { cx = 1 }
                    else if w == "top" { cy = -1 }
                    else if w == "bottom" { cy = 1 }
                    else { return nil }
                }
                if cx == 0 && cy == 0 { return nil }
                // Cardinal directions resolve directly to fixed CSS angles; diagonal corners also store cornerX/Y.
                if cx == 0 {
                    angle = cy < 0 ? 0 : 180
                    cy = 0
                } else if cy == 0 {
                    angle = cx > 0 ? 90 : 270
                    cx = 0
                } else if cx > 0 && cy < 0 {
                    angle = 45
                } else if cx > 0 {
                    angle = 135
                } else if cy < 0 {
                    angle = 315
                } else {
                    angle = 225
                }
                first = 1
            }
        } else if head.hasPrefix("circle") || head.hasPrefix("ellipse") || head.hasPrefix("at ")
            || head.hasPrefix("closest") || head.hasPrefix("farthest") {
            first = 1
            let toks = CssParse.splitSpaces(head)
            if let atIdx = toks.firstIndex(of: "at"), atIdx + 1 < toks.count {
                let posToks = Array(toks[(atIdx + 1)...])
                func axisFraction(_ t: String, horizontal: Bool) -> Float? {
                    switch t {
                    case "left": return horizontal ? 0.0 : nil
                    case "right": return horizontal ? 1.0 : nil
                    case "top": return horizontal ? nil : 0.0
                    case "bottom": return horizontal ? nil : 1.0
                    case "center": return 0.5
                    default:
                        guard let l = CssParse.length(t, c, allowPercent: true, allowNegative: true) else { return nil }
                        if l.px == 0 && l.pct != 0 { return l.pct / 100.0 }
                        if l.isAbsolute { return l.resolve(0) / 100.0 }
                        return nil
                    }
                }
                if posToks.count == 1 {
                    if let fx = axisFraction(posToks[0], horizontal: true) {
                        radCenterX = fx
                    } else if let fy = axisFraction(posToks[0], horizontal: false) {
                        radCenterY = fy
                    }
                } else if posToks.count >= 2 {
                    if let fx = axisFraction(posToks[0], horizontal: true),
                       let fy = axisFraction(posToks[1], horizontal: false) {
                        radCenterX = fx
                        radCenterY = fy
                    } else if let fy = axisFraction(posToks[0], horizontal: false),
                              let fx = axisFraction(posToks[1], horizontal: true) {
                        radCenterX = fx
                        radCenterY = fy
                    }
                }
            }
        }

        var stops: [Stop] = []
        var rawPos: [CssLength?] = []
        var curFlags: [Bool] = []

        func normalizedPos(_ l: CssLength?) -> Float? {
            guard let l = l else { return nil }
            if l.px == 0 && l.pct == 0 { return 0.0 }
            if l.px == 0 && l.pct != 0 { return l.pct / 100.0 }
            return nil
        }

        for i in first..<args.count {
            let parts = CssParse.splitSpaces(args[i])
            if parts.isEmpty { return nil }
            let col = CssColor.parse(parts[0])
            if col == CssColor.INVALID {
                if parts.count == 1 && CssParse.length(parts[0], c, allowPercent: true, allowNegative: true) != nil {
                    continue // color interpolation hint
                }
                return nil
            }
            let isCur = CssColor.isCurrent(col)
            let u32 = isCur ? UInt32(0) : CssColor.argb(col)
            if parts.count == 1 {
                stops.append(Stop(color: u32, position: nil))
                rawPos.append(nil)
                curFlags.append(isCur)
            } else {
                if parts.count > 3 { return nil }
                for k in 1..<parts.count {
                    guard let l = CssParse.length(parts[k], c, allowPercent: true, allowNegative: true) else {
                        return nil
                    }
                    stops.append(Stop(color: u32, position: normalizedPos(l)))
                    rawPos.append(l)
                    curFlags.append(isCur)
                }
            }
        }
        if stops.count < 2 {
            if stops.count == 1 {
                stops.append(Stop(color: stops[0].color, position: nil))
                rawPos.append(nil)
                curFlags.append(curFlags[0])
            } else {
                return nil
            }
        }
        return CssGradient(
            radial: isRadial,
            angleDeg: angle,
            stops: stops,
            cornerX: cx,
            cornerY: cy,
            centerX: radCenterX,
            centerY: radCenterY,
            rawPositions: rawPos,
            currentColorFlags: curFlags
        )
    }
}
