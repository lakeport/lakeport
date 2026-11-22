import Foundation

/// CSS Color 4 parser and utilities returning `0xAARRGGBB` `UInt32` values.
public enum CssColor {
    public static let INVALID: Int64 = -1
    public static let CURRENT: Int64 = -2

    public static func isCurrent(_ v: Int64) -> Bool { v == CURRENT }

    public static func argb(_ v: Int64) -> UInt32 {
        UInt32(truncatingIfNeeded: v & 0xFFFF_FFFF)
    }

    private static let NAMED: [String: UInt32] = {
        let raw = "aliceblue:f0f8ff,antiquewhite:faebd7,aqua:00ffff,aquamarine:7fffd4,azure:f0ffff,beige:f5f5dc,"
            + "bisque:ffe4c4,black:000000,blanchedalmond:ffebcd,blue:0000ff,blueviolet:8a2be2,brown:a52a2a,"
            + "burlywood:deb887,cadetblue:5f9ea0,chartreuse:7fff00,chocolate:d2691e,coral:ff7f50,"
            + "cornflowerblue:6495ed,cornsilk:fff8dc,crimson:dc143c,cyan:00ffff,darkblue:00008b,darkcyan:008b8b,"
            + "darkgoldenrod:b8860b,darkgray:a9a9a9,darkgreen:006400,darkgrey:a9a9a9,darkkhaki:bdb76b,"
            + "darkmagenta:8b008b,darkolivegreen:556b2f,darkorange:ff8c00,darkorchid:9932cc,darkred:8b0000,"
            + "darksalmon:e9967a,darkseagreen:8fbc8f,darkslateblue:483d8b,darkslategray:2f4f4f,"
            + "darkslategrey:2f4f4f,darkturquoise:00ced1,darkviolet:9400d3,deeppink:ff1493,deepskyblue:00bfff,"
            + "dimgray:696969,dimgrey:696969,dodgerblue:1e90ff,firebrick:b22222,floralwhite:fffaf0,"
            + "forestgreen:228b22,fuchsia:ff00ff,gainsboro:dcdcdc,ghostwhite:f8f8ff,gold:ffd700,"
            + "goldenrod:daa520,gray:808080,green:008000,greenyellow:adff2f,grey:808080,honeydew:f0fff0,"
            + "hotpink:ff69b4,indianred:cd5c5c,indigo:4b0082,ivory:fffff0,khaki:f0e68c,lavender:e6e6fa,"
            + "lavenderblush:fff0f5,lawngreen:7cfc00,lemonchiffon:fffacd,lightblue:add8e6,lightcoral:f08080,"
            + "lightcyan:e0ffff,lightgoldenrodyellow:fafad2,lightgray:d3d3d3,lightgreen:90ee90,"
            + "lightgrey:d3d3d3,lightpink:ffb6c1,lightsalmon:ffa07a,lightseagreen:20b2aa,lightskyblue:87cefa,"
            + "lightslategray:778899,lightslategrey:778899,lightsteelblue:b0c4de,lightyellow:ffffe0,lime:00ff00,"
            + "limegreen:32cd32,linen:faf0e6,magenta:ff00ff,maroon:800000,mediumaquamarine:66cdaa,"
            + "mediumblue:0000cd,mediumorchid:ba55d3,mediumpurple:9370db,mediumseagreen:3cb371,"
            + "mediumslateblue:7b68ee,mediumspringgreen:00fa9a,mediumturquoise:48d1cc,mediumvioletred:c71585,"
            + "midnightblue:191970,mintcream:f5fffa,mistyrose:ffe4e1,moccasin:ffe4b5,navajowhite:ffdead,"
            + "navy:000080,oldlace:fdf5e6,olive:808000,olivedrab:6b8e23,orange:ffa500,orangered:ff4500,"
            + "orchid:da70d6,palegoldenrod:eee8aa,palegreen:98fb98,paleturquoise:afeeee,palevioletred:db7093,"
            + "papayawhip:ffefd5,peachpuff:ffdab9,peru:cd853f,pink:ffc0cb,plum:dda0dd,powderblue:b0e0e6,"
            + "purple:800080,rebeccapurple:663399,red:ff0000,rosybrown:bc8f8f,royalblue:4169e1,"
            + "saddlebrown:8b4513,salmon:fa8072,sandybrown:f4a460,seagreen:2e8b57,seashell:fff5ee,"
            + "sienna:a0522d,silver:c0c0c0,skyblue:87ceeb,slateblue:6a5acd,slategray:708090,slategrey:708090,"
            + "snow:fffafa,springgreen:00ff7f,steelblue:4682b4,tan:d2b48c,teal:008080,thistle:d8bfd8,"
            + "tomato:ff6347,turquoise:40e0d0,violet:ee82ee,wheat:f5deb3,white:ffffff,whitesmoke:f5f5f5,"
            + "yellow:ffff00,yellowgreen:9acd32,canvas:ffffff,canvastext:000000,buttonface:efefef,"
            + "buttontext:000000,buttonborder:767676,field:ffffff,fieldtext:000000,graytext:6d6d6d,"
            + "highlight:3390ff,highlighttext:ffffff,linktext:0000ee,accentcolor:2563eb,accentcolortext:ffffff"
        var map: [String: UInt32] = [:]
        map.reserveCapacity(170)
        for kv in raw.split(separator: ",") {
            let parts = kv.split(separator: ":")
            if parts.count == 2, let rgb = UInt32(parts[1], radix: 16) {
                map[String(parts[0])] = 0xFF00_0000 | rgb
            }
        }
        return map
    }()

    public static func namedCount() -> Int { NAMED.count }

    /// Parses a CSS color token to `0 .. 0xFFFFFFFF` ARGB, `CURRENT` (`-2`), or `INVALID` (`-1`).
    public static func parse(_ raw: String) -> Int64 { parseDepth(raw, depth: 0, currentColor: CURRENT) }

    /// Resolves currentColor in nested functions; preserves the top-level currentColor marker.
    public static func parse(_ raw: String, currentColor: UInt32) -> Int64 {
        if CssParse.lower(CssParse.trim(raw)) == "currentcolor" { return CURRENT }
        return parseDepth(raw, depth: 0, currentColor: Int64(currentColor))
    }

    private static func parseDepth(_ raw: String, depth: Int, currentColor: Int64) -> Int64 {
        if depth > 32 { return INVALID }
        let s = CssParse.lower(CssParse.trim(raw))
        if s.isEmpty { return INVALID }
        if s == "transparent" { return 0 }
        if s == "currentcolor" { return currentColor }
        if s.utf8.first == 0x23 { // '#'
            let rest = String(s.dropFirst())
            return hex(rest)
        }
        if let named = NAMED[s] {
            return Int64(named)
        }
        guard let fn = CssParse.functionName(s) else { return INVALID }
        let args = CssParse.functionArgs(s)
        switch fn {
        case "rgb", "rgba": return rgbFn(args)
        case "hsl", "hsla": return hslFn(args)
        case "hwb": return hwbFn(args)
        case "oklab": return oklabFn(args, lch: false)
        case "oklch": return oklabFn(args, lch: true)
        case "color": return colorFn(args)
        case "lab": return labFn(args, lch: false)
        case "lch": return labFn(args, lch: true)
        case "color-mix": return colorMix(args, depth: depth, currentColor: currentColor)
        default: return INVALID
        }
    }

    public static func parseArgb(_ raw: String) -> UInt32? {
        let v = parse(raw)
        if v < 0 { return nil }
        return UInt32(truncatingIfNeeded: v)
    }

    public static func toHex(_ argb: UInt32) -> String {
        let r = Int((argb >> 16) & 0xFF)
        let g = Int((argb >> 8) & 0xFF)
        let b = Int(argb & 0xFF)
        let a = Int((argb >> 24) & 0xFF)
        return "#" + hexByte(r) + hexByte(g) + hexByte(b) + hexByte(a)
    }

    private static func hexByte(_ v: Int) -> String {
        let digits: [UInt8] = Array("0123456789abcdef".utf8)
        let hi = digits[(v >> 4) & 0x0F]
        let lo = digits[v & 0x0F]
        return String(decoding: [hi, lo], as: UTF8.self)
    }

    /// Relative luminance (sRGB) of an opaque color.
    public static func luminance(_ argb: UInt32) -> Double {
        let r = linear(Double((argb >> 16) & 0xFF) / 255.0)
        let g = linear(Double((argb >> 8) & 0xFF) / 255.0)
        let b = linear(Double(argb & 0xFF) / 255.0)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Linearly interpolates ARGB channels for `t` clamped to `[0, 1]`.
    public static func lerp(_ a: UInt32, _ b: UInt32, _ t: Float) -> UInt32 {
        let u = Swift.max(0.0, Swift.min(1.0, t))
        let a0 = Float((a >> 24) & 0xFF)
        let r0 = Float((a >> 16) & 0xFF)
        let g0 = Float((a >> 8) & 0xFF)
        let b0 = Float(a & 0xFF)

        let a1 = Float((b >> 24) & 0xFF)
        let r1 = Float((b >> 16) & 0xFF)
        let g1 = Float((b >> 8) & 0xFF)
        let b1 = Float(b & 0xFF)

        let aa = clamp255(Int((a0 + (a1 - a0) * u + 0.5).rounded(.down)))
        let rr = clamp255(Int((r0 + (r1 - r0) * u + 0.5).rounded(.down)))
        let gg = clamp255(Int((g0 + (g1 - g0) * u + 0.5).rounded(.down)))
        let bb = clamp255(Int((b0 + (b1 - b0) * u + 0.5).rounded(.down)))
        return (UInt32(aa) << 24) | (UInt32(rr) << 16) | (UInt32(gg) << 8) | UInt32(bb)
    }

    // MARK: - Internal Color Math

    private static func hexDigit(_ b: UInt8) -> Int? {
        if b >= 0x30 && b <= 0x39 { return Int(b - 0x30) }
        if b >= 0x61 && b <= 0x66 { return Int(b - 0x61 + 10) }
        if b >= 0x41 && b <= 0x46 { return Int(b - 0x41 + 10) }
        return nil
    }

    private static func hex(_ h: String) -> Int64 {
        let bytes = Array(h.utf8)
        var digits: [Int] = []
        digits.reserveCapacity(bytes.count)
        for b in bytes {
            guard let d = hexDigit(b) else { return INVALID }
            digits.append(d)
        }
        let r: Int
        let g: Int
        let b: Int
        var a: Int = 255
        switch digits.count {
        case 3, 4:
            r = digits[0] * 17
            g = digits[1] * 17
            b = digits[2] * 17
            if digits.count == 4 { a = digits[3] * 17 }
        case 6, 8:
            r = (digits[0] << 4) | digits[1]
            g = (digits[2] << 4) | digits[3]
            b = (digits[4] << 4) | digits[5]
            if digits.count == 8 { a = (digits[6] << 4) | digits[7] }
        default:
            return INVALID
        }
        return pack(a, r, g, b)
    }

    private static func pack(_ a: Int, _ r: Int, _ g: Int, _ b: Int) -> Int64 {
        let u = (UInt32(clamp255(a)) << 24)
            | (UInt32(clamp255(r)) << 16)
            | (UInt32(clamp255(g)) << 8)
            | UInt32(clamp255(b))
        return Int64(u)
    }

    private static func clamp255(_ v: Int) -> Int {
        v < 0 ? 0 : (v > 255 ? 255 : v)
    }

    private static func to255(_ unit: Double) -> Int {
        let clamped = Swift.max(0.0, Swift.min(1.0, unit))
        return Int((clamped * 255.0 + 0.5).rounded(.down))
    }

    private static func components(_ args: String, count n: Int) -> (channels: [String], alpha: String?)? {
        if args.utf8.contains(0x2C) { // ','
            var parts = CssParse.splitTopLevel(args, 0x2C)
            var alpha: String? = nil
            if parts.count == n + 1 {
                alpha = parts.removeLast()
            }
            if parts.count != n { return nil }
            return (parts, alpha)
        } else {
            var parts = CssParse.splitSpaces(args)
            var alpha: String? = nil
            if let slash = parts.firstIndex(of: "/") {
                if slash != n || parts.count != n + 2 { return nil }
                alpha = parts[n + 1]
                parts = Array(parts[0..<n])
            }
            if parts.count != n { return nil }
            return (parts, alpha)
        }
    }

    private static func numPct(_ t: String, full: Double) -> Double? {
        if t == "none" { return 0.0 }
        if t.hasSuffix("%") {
            let v = CssParse.number(String(t.dropLast()))
            if !v.isFinite { return nil }
            return v / 100.0 * full
        }
        let v = CssParse.number(t)
        if !v.isFinite { return nil }
        return v
    }

    private static func parseAlpha(_ t: String?) -> Double? {
        guard let t = t else { return 1.0 }
        guard let v = numPct(t, full: 1.0) else { return nil }
        return Swift.max(0.0, Swift.min(1.0, v))
    }

    private static func parseHue(_ t: String) -> Double? {
        if t == "none" { return 0.0 }
        let v = CssParse.number(t)
        if !v.isNaN { return v }
        let d = CssParse.angleDeg(t)
        if d.isNaN { return nil }
        return Double(d)
    }

    private static func rgbFn(_ args: String) -> Int64 {
        guard let c = components(args, count: 3),
              let r0 = numPct(c.channels[0], full: 255.0),
              let g0 = numPct(c.channels[1], full: 255.0),
              let b0 = numPct(c.channels[2], full: 255.0),
              let al = parseAlpha(c.alpha) else {
            return INVALID
        }
        let r = Int((r0 + 0.5).rounded(.down))
        let g = Int((g0 + 0.5).rounded(.down))
        let b = Int((b0 + 0.5).rounded(.down))
        return pack(to255(al), r, g, b)
    }

    private static func hslFn(_ args: String) -> Int64 {
        guard let c = components(args, count: 3),
              let h = parseHue(c.channels[0]),
              let sRaw = numPct(c.channels[1], full: 100.0),
              let lRaw = numPct(c.channels[2], full: 100.0),
              let al = parseAlpha(c.alpha) else {
            return INVALID
        }
        let s = Swift.max(0.0, Swift.min(1.0, sRaw / 100.0))
        let l = Swift.max(0.0, Swift.min(1.0, lRaw / 100.0))
        let rgb = hslToRgb(h, s, l)
        return pack(to255(al), to255(rgb.0), to255(rgb.1), to255(rgb.2))
    }

    private static func hslToRgb(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
        var hh = h.truncatingRemainder(dividingBy: 360.0)
        if hh < 0 { hh += 360.0 }
        let ns = [0.0, 8.0, 4.0]
        var out = [0.0, 0.0, 0.0]
        for i in 0..<3 {
            let k = (ns[i] + hh / 30.0).truncatingRemainder(dividingBy: 12.0)
            let a = s * Swift.min(l, 1.0 - l)
            out[i] = l - a * Swift.max(-1.0, Swift.min(Swift.min(k - 3.0, 9.0 - k), 1.0))
        }
        return (out[0], out[1], out[2])
    }

    private static func hwbFn(_ args: String) -> Int64 {
        guard let c = components(args, count: 3),
              let h = parseHue(c.channels[0]),
              let wRaw = numPct(c.channels[1], full: 100.0),
              let blRaw = numPct(c.channels[2], full: 100.0),
              let al = parseAlpha(c.alpha) else {
            return INVALID
        }
        let w = wRaw / 100.0
        let bl = blRaw / 100.0
        let r: Double, g: Double, b: Double
        if w + bl >= 1.0 {
            let gr = w / (w + bl)
            r = gr; g = gr; b = gr
        } else {
            let base = hslToRgb(h, 1.0, 0.5)
            let f = 1.0 - w - bl
            r = base.0 * f + w
            g = base.1 * f + w
            b = base.2 * f + w
        }
        return pack(to255(al), to255(r), to255(g), to255(b))
    }

    private static func oklabFn(_ args: String, lch: Bool) -> Int64 {
        guard let c = components(args, count: 3),
              let L = numPct(c.channels[0], full: 1.0),
              let al = parseAlpha(c.alpha) else {
            return INVALID
        }
        let a: Double
        let b: Double
        if lch {
            guard let C = numPct(c.channels[1], full: 0.4),
                  let deg = parseHue(c.channels[2]) else {
                return INVALID
            }
            let rad = deg * Double.pi / 180.0
            a = Swift.max(0, C) * cos(rad)
            b = Swift.max(0, C) * sin(rad)
        } else {
            guard let a0 = numPct(c.channels[1], full: 0.4),
                  let b0 = numPct(c.channels[2], full: 0.4) else {
                return INVALID
            }
            a = a0
            b = b0
        }
        let rgb = oklabToSrgb(Swift.max(0, Swift.min(1, L)), a, b)
        guard rgb.0.isFinite && rgb.1.isFinite && rgb.2.isFinite else { return INVALID }
        return pack(to255(al), to255(rgb.0), to255(rgb.1), to255(rgb.2))
    }

    private static func labFn(_ args: String, lch: Bool) -> Int64 {
        guard let c = components(args, count: 3),
              let light = numPct(c.channels[0], full: 100),
              let axis = numPct(c.channels[1], full: lch ? 150 : 125),
              let third = lch ? parseHue(c.channels[2]) : numPct(c.channels[2], full: 125),
              let alpha = parseAlpha(c.alpha) else { return INVALID }
        let L = Swift.max(0, Swift.min(100, light))
        let a = lch ? Swift.max(0, axis) * cos(third * Double.pi / 180) : axis
        let b = lch ? Swift.max(0, axis) * sin(third * Double.pi / 180) : third
        let rgb = labToSrgb(L, a, b)
        guard rgb.0.isFinite && rgb.1.isFinite && rgb.2.isFinite else { return INVALID }
        return pack(to255(alpha), to255(rgb.0), to255(rgb.1), to255(rgb.2))
    }

    private static func labToSrgb(_ L: Double, _ a: Double, _ b: Double) -> (Double, Double, Double) {
        let fy = (L + 16) / 116
        var f = [fy + a / 500, fy, fy - b / 200]
        for i in 0..<3 { f[i] = f[i] > 6.0 / 29 ? f[i]*f[i]*f[i] : (116*f[i]-16)/(24389.0/27) }
        let x = f[0] * 0.9642956764, y = f[1], z = f[2] * 0.8251046025
        let X = 0.9554734527*x - 0.0230985369*y + 0.0632593087*z
        let Y = -0.0283697069*x + 1.0099954580*y + 0.02104139897*z
        let Z = 0.0123140017*x - 0.0205076964*y + 1.3303659366*z
        let r = gamma(3.2409699419*X - 1.5373831776*Y - 0.4986107603*Z)
        let g = gamma(-0.9692436363*X + 1.8759675015*Y + 0.0415550574*Z)
        let bb = gamma(0.0556300797*X - 0.2039769589*Y + 1.0569715142*Z)
        return (r, g, bb)
    }

    private static func srgbToLab(_ r0: Double, _ g0: Double, _ b0: Double) -> (Double, Double, Double) {
        let r=linear(r0), g=linear(g0), b=linear(b0)
        let X=0.4123907993*r+0.3575843394*g+0.1804807884*b
        let Y=0.2126390059*r+0.7151686788*g+0.07219231536*b
        let Z=0.01933081872*r+0.11919477979*g+0.95053215225*b
        var f=[(1.0479298208*X+0.0229467933*Y-0.05019222954*Z)/0.9642956764,
            0.02962781569*X+0.99043448457*Y-0.01707382503*Z,
            (-0.00924305815*X+0.0150551449*Y+0.7518742814*Z)/0.8251046025]
        for i in 0..<3 { f[i] = f[i]>216.0/24389 ? cbrt(f[i]) : ((24389.0/27)*f[i]+16)/116 }
        return (116*f[1]-16,500*(f[0]-f[1]),200*(f[1]-f[2]))
    }

    private static func colorFn(_ args: String) -> Int64 {
        let parts = CssParse.splitSpaces(args)
        guard let space = parts.first else { return INVALID }
        if space != "srgb" && space != "display-p3" && space != "srgb-linear" { return INVALID }
        let rest = parts.dropFirst().joined(separator: " ")
        guard let c = components(rest, count: 3),
              var r = numPct(c.channels[0], full: 1.0),
              var g = numPct(c.channels[1], full: 1.0),
              var b = numPct(c.channels[2], full: 1.0),
              let al = parseAlpha(c.alpha) else {
            return INVALID
        }
        if space == "srgb-linear" {
            r = gamma(r)
            g = gamma(g)
            b = gamma(b)
        } else if space == "display-p3" {
            let lr = linear(r), lg = linear(g), lb = linear(b)
            r = gamma(1.2249401763*lr - 0.2249401763*lg)
            g = gamma(-0.0420569547*lr + 1.0420569547*lg)
            b = gamma(-0.0196375546*lr - 0.0786360456*lg + 1.0982736001*lb)
        }
        return pack(to255(al), to255(r), to255(g), to255(b))
    }

    private static func oklabToSrgb(_ L: Double, _ a: Double, _ b: Double) -> (Double, Double, Double) {
        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b
        let l = l_ * l_ * l_
        let m = m_ * m_ * m_
        let s = s_ * s_ * s_
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let bb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        return (gamma(r), gamma(g), gamma(bb))
    }

    private static func srgbToOklab(_ r0: Double, _ g0: Double, _ b0: Double) -> (Double, Double, Double) {
        let r = linear(r0)
        let g = linear(g0)
        let b = linear(b0)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    private static func gamma(_ x: Double) -> Double {
        let v = x <= 0.0031308 ? 12.92 * x : 1.055 * pow(Swift.max(x, 0.0), 1.0 / 2.4) - 0.055
        return Swift.max(0.0, Swift.min(1.0, v))
    }

    private static func linear(_ x: Double) -> Double {
        x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    private static func colorMix(_ args: String, depth: Int, currentColor: Int64) -> Int64 {
        let parts = CssParse.splitTopLevel(args, 0x2C)
        if parts.count != 3 { return INVALID }
        let inToks = CssParse.splitSpaces(parts[0])
        if inToks.count < 2 || inToks[0] != "in" { return INVALID }
        let space = inToks[1]
        if space != "srgb" && space != "oklab" && space != "oklch" && space != "srgb-linear" && space != "lab" && space != "lch" {
            return INVALID
        }
        let polar = space == "oklch" || space == "lch"
        var method = "shorter"
        if inToks.count != 2 {
            guard polar && inToks.count == 4 && inToks[3] == "hue" else { return INVALID }
            method = inToks[2]
            guard ["shorter", "longer", "increasing", "decreasing"].contains(method) else { return INVALID }
        }
        var p = [0.0, 0.0]
        var col: [Int64] = [INVALID, INVALID]
        var hasP = [false, false]
        for i in 0..<2 {
            let toks = CssParse.splitSpaces(parts[i + 1])
            var colorTok: String? = nil
            for x in toks {
                if x.hasSuffix("%") {
                    let pv = CssParse.number(String(x.dropLast()))
                    if pv.isFinite {
                        if hasP[i] || pv < 0 || pv > 100 { return INVALID }
                        p[i] = pv / 100.0
                        hasP[i] = true
                        continue
                    }
                }
                if colorTok == nil {
                    colorTok = x
                } else {
                    return INVALID
                }
            }
            guard let ct = colorTok else { return INVALID }
            col[i] = parseDepth(ct, depth: depth + 1, currentColor: currentColor)
            if col[i] == INVALID || col[i] == CURRENT { return INVALID }
        }
        if !hasP[0] && !hasP[1] {
            p[0] = 0.5; p[1] = 0.5
        } else if !hasP[0] {
            p[0] = 1.0 - p[1]
        } else if !hasP[1] {
            p[1] = 1.0 - p[0]
        }
        let sum = p[0] + p[1]
        if sum <= 0.0 { return INVALID }
        let mult = Swift.min(sum, 1.0)
        let w0 = p[0] / sum
        let w1 = p[1] / sum

        var chs: [[Double]] = [[0, 0, 0], [0, 0, 0]]
        var alphas = [0.0, 0.0]
        for i in 0..<2 {
            let v = argb(col[i])
            alphas[i] = Double((v >> 24) & 0xFF) / 255.0
            let r = Double((v >> 16) & 0xFF) / 255.0
            let g = Double((v >> 8) & 0xFF) / 255.0
            let b = Double(v & 0xFF) / 255.0
            if space == "srgb" {
                chs[i] = [r, g, b]
            } else if space == "srgb-linear" {
                chs[i] = [linear(r), linear(g), linear(b)]
            } else {
                let lab = (space == "lab" || space == "lch") ? srgbToLab(r, g, b) : srgbToOklab(r, g, b)
                chs[i] = [lab.0, lab.1, lab.2]
            }
            if polar {
                let C = hypot(chs[i][1], chs[i][2])
                let H = atan2(chs[i][2], chs[i][1]) * 180 / Double.pi
                chs[i][1] = C
                chs[i][2] = H < 0 ? H + 360 : H
            }
        }
        if polar {
            if chs[0][1] < 0.00001 || alphas[0] == 0 { chs[0][2] = chs[1][2] }
            if chs[1][1] < 0.00001 || alphas[1] == 0 { chs[1][2] = chs[0][2] }
            let delta = chs[1][2] - chs[0][2]
            if method == "shorter" {
                if delta > 180 { chs[0][2] += 360 } else if delta < -180 { chs[1][2] += 360 }
            } else if method == "longer" {
                if delta > 0 && delta < 180 { chs[0][2] += 360 } else if delta <= 0 && delta > -180 { chs[1][2] += 360 }
            } else if method == "increasing" && delta < 0 { chs[1][2] += 360 }
            else if method == "decreasing" && delta > 0 { chs[0][2] += 360 }
        }
        let alpha = alphas[0] * w0 + alphas[1] * w1
        var out = [0.0, 0.0, 0.0]
        for k in 0..<3 {
            let pre = chs[0][k] * alphas[0] * w0 + chs[1][k] * alphas[1] * w1
            out[k] = alpha > 0 ? pre / alpha : 0.0
        }
        if polar {
            let h = (chs[0][2]*w0 + chs[1][2]*w1) * Double.pi / 180
            let C = out[1]
            out[1] = C * cos(h)
            out[2] = C * sin(h)
        }
        let rgb: (Double, Double, Double)
        if space == "srgb" {
            rgb = (out[0], out[1], out[2])
        } else if space == "srgb-linear" {
            rgb = (gamma(out[0]), gamma(out[1]), gamma(out[2]))
        } else {
            rgb = (space == "lab" || space == "lch") ? labToSrgb(out[0], out[1], out[2]) : oklabToSrgb(out[0], out[1], out[2])
        }
        return pack(to255(alpha * mult), to255(rgb.0), to255(rgb.1), to255(rgb.2))
    }
}
