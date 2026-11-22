import Foundation

/// Pure CSS Transitions 1 and CSS Animations 1 value types, shorthand expansion, and cubic-bezier / steps easing.
public enum CssAnimation {
    public static let DIR_NORMAL: Int = 0
    public static let DIR_REVERSE: Int = 1
    public static let DIR_ALTERNATE: Int = 2
    public static let DIR_ALTERNATE_REVERSE: Int = 3

    public static let FILL_NONE: Int = 0
    public static let FILL_FORWARDS: Int = 1
    public static let FILL_BACKWARDS: Int = 2
    public static let FILL_BOTH: Int = 3

    /// Pure CSS easing function (`cubic-bezier` or `steps`).
    public struct Easing: Equatable, Hashable, Sendable {
        public let steps: Bool
        public let x1: Float
        public let y1: Float
        public let x2: Float
        public let y2: Float
        public let stepCount: Int
        public let jumpStart: Bool

        private init(
            steps: Bool,
            x1: Float,
            y1: Float,
            x2: Float,
            y2: Float,
            stepCount: Int,
            jumpStart: Bool
        ) {
            self.steps = steps
            self.x1 = x1 == 0 ? 0 : x1
            self.y1 = y1 == 0 ? 0 : y1
            self.x2 = x2 == 0 ? 0 : x2
            self.y2 = y2 == 0 ? 0 : y2
            self.stepCount = stepCount
            self.jumpStart = jumpStart
        }

        public static let LINEAR = Easing(steps: false, x1: 0, y1: 0, x2: 1, y2: 1, stepCount: 0, jumpStart: false)
        public static let EASE = Easing(steps: false, x1: 0.25, y1: 0.1, x2: 0.25, y2: 1, stepCount: 0, jumpStart: false)
        public static let EASE_IN = Easing(steps: false, x1: 0.42, y1: 0, x2: 1, y2: 1, stepCount: 0, jumpStart: false)
        public static let EASE_OUT = Easing(steps: false, x1: 0, y1: 0, x2: 0.58, y2: 1, stepCount: 0, jumpStart: false)
        public static let EASE_IN_OUT = Easing(steps: false, x1: 0.42, y1: 0, x2: 0.58, y2: 1, stepCount: 0, jumpStart: false)

        public static func cubic(_ x1: Float, _ y1: Float, _ x2: Float, _ y2: Float) -> Easing {
            Easing(steps: false, x1: x1, y1: y1, x2: x2, y2: y2, stepCount: 0, jumpStart: false)
        }

        public static func cubic(x1: Float, y1: Float, x2: Float, y2: Float) -> Easing {
            cubic(x1, y1, x2, y2)
        }

        public static func steps(_ count: Int, _ jumpStart: Bool) -> Easing {
            Easing(steps: true, x1: 0, y1: 0, x2: 1, y2: 1, stepCount: count, jumpStart: jumpStart)
        }

        public static func steps(_ count: Int) -> Easing {
            steps(count, false)
        }

        public static func steps(count: Int, jumpStart: Bool) -> Easing {
            steps(count, jumpStart)
        }

        /// Evaluates progress for `t` in `[0, 1]` (overshoot `y1`/`y2` supported for spring-like curves).
        public func sample(_ t: Float) -> Float {
            if t <= 0 { return 0 }
            if t >= 1 { return 1 }
            if self.steps {
                let scaled = Double(t) * Double(stepCount)
                let idx = jumpStart ? ceil(scaled) : floor(scaled)
                return Float(Swift.max(0.0, Swift.min(1.0, idx / Double(stepCount))))
            }
            if x1 == y1 && x2 == y2 { return t }
            let target = Double(t)
            let dx1 = Double(x1), dx2 = Double(x2)
            let dy1 = Double(y1), dy2 = Double(y2)
            var u = target
            var lo = 0.0
            var hi = 1.0
            for _ in 0..<8 {
                let x = Self.bezier(u, dx1, dx2) - target
                if abs(x) < 1e-5 { break }
                let dx = Self.bezierDeriv(u, dx1, dx2)
                if abs(dx) < 1e-6 { break }
                if x > 0 { hi = u } else { lo = u }
                let next = u - x / dx
                u = (next <= lo || next >= hi) ? 0.5 * (lo + hi) : next
            }
            for _ in 0..<8 {
                let x = Self.bezier(u, dx1, dx2) - target
                if abs(x) < 1e-5 { break }
                if x > 0 { hi = u } else { lo = u }
                u = 0.5 * (lo + hi)
            }
            return Float(Self.bezier(u, dy1, dy2))
        }

        private static func bezier(_ u: Double, _ p1: Double, _ p2: Double) -> Double {
            let inv = 1.0 - u
            return 3.0 * inv * inv * u * p1 + 3.0 * inv * u * u * p2 + u * u * u
        }

        private static func bezierDeriv(_ u: Double, _ p1: Double, _ p2: Double) -> Double {
            let inv = 1.0 - u
            return 3.0 * inv * inv * p1 + 6.0 * inv * u * (p2 - p1) + 3.0 * u * u * (1.0 - p2)
        }
    }

    public struct Transition: Equatable, Hashable, Sendable {
        public let property: String
        public let durationMs: Float
        public let delayMs: Float
        public let easing: Easing

        public init(property: String, durationMs: Float, delayMs: Float, easing: Easing) {
            self.property = property
            self.durationMs = durationMs == 0 ? 0 : durationMs
            self.delayMs = delayMs == 0 ? 0 : delayMs
            self.easing = easing
        }
    }

    public struct Animation: Equatable, Hashable, Sendable {
        public let name: String
        public let durationMs: Float
        public let delayMs: Float
        public let iterations: Float
        public let easing: Easing
        public let direction: Int
        public let fillMode: Int

        public init(
            name: String,
            durationMs: Float,
            delayMs: Float,
            iterations: Float,
            easing: Easing,
            direction: Int,
            fillMode: Int
        ) {
            self.name = name
            self.durationMs = durationMs == 0 ? 0 : durationMs
            self.delayMs = delayMs == 0 ? 0 : delayMs
            self.iterations = iterations
            self.easing = easing
            self.direction = direction
            self.fillMode = fillMode
        }
    }

    /// Directed iteration progress (0...1) of a finite animation in its after phase (CSS Animations 1 + Web Animations 1
    /// section 4.8): integral iteration counts end at progress 1 of the last iteration, fractional counts at the fraction,
    /// and a zero count at 0; `reverse` / `alternate` / `alternate-reverse` then flip it per iteration parity.
    /// `nil` for infinite / invalid counts (an infinite animation never comes to rest).
    public static func restingProgress(_ a: Animation) -> Float? {
        let n = a.iterations
        if n.isNaN || n.isInfinite || n < 0 || n > 1_000_000 { return nil }
        var iter: Float
        var p: Float
        if n == 0 {
            iter = 0
            p = 0
        } else if n == n.rounded(.down) {
            iter = n - 1
            p = 1
        } else {
            iter = n.rounded(.down)
            p = n - iter
        }
        let odd = Int(iter) % 2 == 1
        switch a.direction {
        case DIR_REVERSE:
            p = 1 - p
        case DIR_ALTERNATE:
            if odd { p = 1 - p }
        case DIR_ALTERNATE_REVERSE:
            if !odd { p = 1 - p }
        default:
            break
        }
        return p
    }

    public static func findTransition(_ list: [Transition], property: String) -> Transition? {
        var best: Transition? = nil
        for t in list where t.property == property || t.property == "all" {
            best = t
        }
        return best
    }

    public static func findTransition(_ list: [Transition], _ property: String) -> Transition? {
        findTransition(list, property: property)
    }

    // MARK: - Parsing & Shorthands

    public static func parseTimeMs(_ raw: String, allowNegative: Bool) -> Float {
        let t = CssParse.lower(CssParse.trim(raw))
        if t.isEmpty { return .nan }
        let bytes = Array(t.utf8)
        var end = 0
        let v = CssParse.scanNumber(bytes, 0, &end)
        if v.isNaN { return .nan }
        let unit = String(decoding: bytes[end..<bytes.count], as: UTF8.self)
        let ms: Double
        if unit == "ms" {
            ms = v
        } else if unit == "s" {
            ms = v * 1000.0
        } else if unit.isEmpty && v == 0 {
            ms = 0.0
        } else {
            return .nan
        }
        if !allowNegative && ms < 0 { return .nan }
        return Float(ms)
    }

    public static func parseEasing(_ raw: String) -> Easing? {
        let t = CssParse.lower(CssParse.trim(raw))
        switch t {
        case "linear": return .LINEAR
        case "ease": return .EASE
        case "ease-in": return .EASE_IN
        case "ease-out": return .EASE_OUT
        case "ease-in-out": return .EASE_IN_OUT
        case "step-start": return .steps(1, true)
        case "step-end": return .steps(1, false)
        default: break
        }
        let fn = CssParse.functionName(t)
        if fn == "cubic-bezier" {
            let a = CssParse.splitTopLevel(CssParse.functionArgs(t), 0x2C)
            if a.count != 4 { return nil }
            let x1 = CssParse.number(a[0])
            let y1 = CssParse.number(a[1])
            let x2 = CssParse.number(a[2])
            let y2 = CssParse.number(a[3])
            if x1.isNaN || y1.isNaN || x2.isNaN || y2.isNaN { return nil }
            if x1 < 0 || x1 > 1 || x2 < 0 || x2 > 1 { return nil }
            return .cubic(Float(x1), Float(y1), Float(x2), Float(y2))
        }
        if fn == "steps" {
            let a = CssParse.splitTopLevel(CssParse.functionArgs(t), 0x2C)
            if a.isEmpty || a.count > 2 { return nil }
            let n = CssParse.number(a[0])
            if n.isNaN || n < 1 || n != floor(n) { return nil }
            var start = false
            if a.count == 2 {
                let p = CssParse.lower(a[1])
                if p == "start" || p == "jump-start" {
                    start = true
                } else if p == "end" || p == "jump-end" || p == "jump-none" || p == "jump-both" {
                    start = false
                } else {
                    return nil
                }
            }
            return .steps(Int(n), start)
        }
        return nil
    }

    public static func parseDirection(_ raw: String) -> Int {
        switch CssParse.lower(CssParse.trim(raw)) {
        case "normal": return DIR_NORMAL
        case "reverse": return DIR_REVERSE
        case "alternate": return DIR_ALTERNATE
        case "alternate-reverse": return DIR_ALTERNATE_REVERSE
        default: return -1
        }
    }

    public static func parseFillMode(_ raw: String) -> Int {
        switch CssParse.lower(CssParse.trim(raw)) {
        case "none": return FILL_NONE
        case "forwards": return FILL_FORWARDS
        case "backwards": return FILL_BACKWARDS
        case "both": return FILL_BOTH
        default: return -1
        }
    }

    public static func parseIterations(_ raw: String) -> Float {
        let l = CssParse.lower(CssParse.trim(raw))
        if l == "infinite" { return .infinity }
        let n = CssParse.number(l)
        if n.isNaN || n < 0 { return .nan }
        return Float(n)
    }

    static func expandTransition(_ raw: String, into out: inout [String: String]) -> [String: String]? {
        let items = CssParse.splitTopLevel(CssParse.trim(raw), 0x2C)
        if items.isEmpty { return nil }
        var props: [String] = []
        var durs: [String] = []
        var easings: [String] = []
        var delays: [String] = []
        for item in items {
            let toks = CssParse.splitSpaces(item)
            if toks.isEmpty { return nil }
            if toks.count == 1 && CssParse.lower(toks[0]) == "none" {
                props.append("none")
                durs.append("0s")
                easings.append("ease")
                delays.append("0s")
                continue
            }
            var prop: String? = nil
            var dur: String? = nil
            var ease: String? = nil
            var delay: String? = nil
            for tok in toks {
                if !parseTimeMs(tok, allowNegative: true).isNaN {
                    if dur == nil {
                        if parseTimeMs(tok, allowNegative: false).isNaN { return nil }
                        dur = tok
                    } else if delay == nil {
                        delay = tok
                    } else {
                        return nil
                    }
                } else if ease == nil && parseEasing(tok) != nil {
                    ease = tok
                } else if prop == nil && isIdent(tok) {
                    prop = CssParse.lower(tok)
                } else {
                    return nil
                }
            }
            props.append(prop ?? "all")
            durs.append(dur ?? "0s")
            easings.append(ease ?? "ease")
            delays.append(delay ?? "0s")
        }
        out["transition-property"] = props.joined(separator: ", ")
        out["transition-duration"] = durs.joined(separator: ", ")
        out["transition-timing-function"] = easings.joined(separator: ", ")
        out["transition-delay"] = delays.joined(separator: ", ")
        return out
    }

    static func expandAnimation(_ raw: String, into out: inout [String: String]) -> [String: String]? {
        let items = CssParse.splitTopLevel(CssParse.trim(raw), 0x2C)
        if items.isEmpty { return nil }
        var names: [String] = []
        var durs: [String] = []
        var easings: [String] = []
        var delays: [String] = []
        var iters: [String] = []
        var dirs: [String] = []
        var fills: [String] = []
        for item in items {
            let toks = CssParse.splitSpaces(item)
            if toks.isEmpty { return nil }
            var name: String? = nil
            var dur: String? = nil
            var ease: String? = nil
            var delay: String? = nil
            var iter: String? = nil
            var dir: String? = nil
            var fill: String? = nil
            for tok in toks {
                let l = CssParse.lower(tok)
                if l == "running" || l == "paused" { continue }
                if !parseTimeMs(tok, allowNegative: true).isNaN {
                    if dur == nil {
                        if parseTimeMs(tok, allowNegative: false).isNaN { return nil }
                        dur = tok
                    } else if delay == nil {
                        delay = tok
                    } else {
                        return nil
                    }
                } else if ease == nil && parseEasing(tok) != nil {
                    ease = tok
                } else if dir == nil && parseDirection(l) >= 0 {
                    dir = l
                } else if fill == nil && (l != "none" || name != nil) && parseFillMode(l) >= 0 {
                    fill = l
                } else if iter == nil && !parseIterations(l).isNaN {
                    iter = l
                } else if name == nil && isIdent(tok) {
                    name = tok
                } else if fill == nil && l == "none" {
                    fill = "none"
                } else {
                    return nil
                }
            }
            names.append(name ?? "none")
            durs.append(dur ?? "0s")
            easings.append(ease ?? "ease")
            delays.append(delay ?? "0s")
            iters.append(iter ?? "1")
            dirs.append(dir ?? "normal")
            fills.append(fill ?? "none")
        }
        out["animation-name"] = names.joined(separator: ", ")
        out["animation-duration"] = durs.joined(separator: ", ")
        out["animation-timing-function"] = easings.joined(separator: ", ")
        out["animation-delay"] = delays.joined(separator: ", ")
        out["animation-iteration-count"] = iters.joined(separator: ", ")
        out["animation-direction"] = dirs.joined(separator: ", ")
        out["animation-fill-mode"] = fills.joined(separator: ", ")
        return out
    }

    static func buildTransitions(
        props: [String],
        durs: [Float],
        easings: [Easing],
        delays: [Float]
    ) -> [Transition] {
        if props.isEmpty || (props.count == 1 && props[0] == "none") { return [] }
        var out: [Transition] = []
        out.reserveCapacity(props.count)
        for i in 0..<props.count {
            let p = props[i]
            if p == "none" { continue }
            let dur = durs.isEmpty ? Float(0) : durs[i % durs.count]
            let del = delays.isEmpty ? Float(0) : delays[i % delays.count]
            let e = easings.isEmpty ? Easing.EASE : easings[i % easings.count]
            if dur > 0 || del > 0 {
                out.append(Transition(property: p, durationMs: dur, delayMs: del, easing: e))
            }
        }
        return out
    }

    static func buildAnimations(
        names: [String],
        durs: [Float],
        easings: [Easing],
        delays: [Float],
        iters: [Float],
        dirs: [Int],
        fills: [Int]
    ) -> [Animation] {
        if names.isEmpty { return [] }
        var out: [Animation] = []
        out.reserveCapacity(names.count)
        for i in 0..<names.count {
            let nm = names[i]
            if CssParse.lower(nm) == "none" { continue }
            let dur = durs.isEmpty ? Float(0) : durs[i % durs.count]
            let del = delays.isEmpty ? Float(0) : delays[i % delays.count]
            let e = easings.isEmpty ? Easing.EASE : easings[i % easings.count]
            let it = iters.isEmpty ? Float(1) : iters[i % iters.count]
            let dir = dirs.isEmpty ? DIR_NORMAL : dirs[i % dirs.count]
            let fill = fills.isEmpty ? FILL_NONE : fills[i % fills.count]
            out.append(
                Animation(
                    name: nm,
                    durationMs: dur,
                    delayMs: del,
                    iterations: it,
                    easing: e,
                    direction: dir,
                    fillMode: fill
                )
            )
        }
        return out
    }

    static func isIdent(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        if bytes.isEmpty { return false }
        for b in bytes where !CssParse.isIdentChar(b) {
            return false
        }
        return true
    }
}
