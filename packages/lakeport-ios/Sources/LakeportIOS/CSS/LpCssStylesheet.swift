import Foundation

/// Zero-dependency parser for the `.lpcss` v1 binary stylesheet IR (little-endian).
///
/// Parsing is strict and fails closed with `FormatError`: every index, enum code, reserved field,
/// UTF-8 sequence, pseudo-element placement, and length is validated, and trailing bytes are rejected.
public final class LpCssStylesheet: Sendable {
    public static let MAGIC: UInt32 = 0x5343504C // "LPCS"
    public static let VERSION: Int = 1
    public static let HEADER_BYTES: Int = 24
    public static let UNLAYERED: Int = 0xFFFF

    // Header flag bit 0 enables registrationCount in word 20 and 13-byte registration entries
    // after keyframes: nameIdx:u32, syntaxIdx:u32, inherits:u8, initialIdx:u32 (max = absent).
    public static let MEDIA_MIN_WIDTH: Int = 1
    public static let MEDIA_MAX_WIDTH: Int = 2
    public static let MEDIA_DARK: Int = 4
    public static let MEDIA_LIGHT: Int = 8
    public static let MEDIA_HOVER: Int = 16

    public static let COMB_TARGET: Int = 0
    public static let COMB_DESCENDANT: Int = 1
    public static let COMB_CHILD: Int = 2
    public static let COMB_NEXT_SIBLING: Int = 3
    public static let COMB_SUBSEQUENT_SIBLING: Int = 4

    public static let ATTR_EXISTS: Int = 0
    public static let ATTR_EQUALS: Int = 1

    public struct FormatError: Error, Equatable, Sendable, CustomStringConvertible {
        public let message: String
        public let offset: Int

        public init(message: String, offset: Int) {
            self.message = message
            self.offset = offset
        }

        public var description: String {
            "\(message) at byte \(offset)"
        }
    }

    public struct PropertyRegistration: Equatable, Sendable {
        public let name: String
        public let syntax: String
        public let inherits: Bool
        public let initialValue: String?

        public init(name: String, syntax: String, inherits: Bool, initialValue: String?) {
            self.name = name
            self.syntax = syntax
            self.inherits = inherits
            self.initialValue = initialValue
        }
    }

    public struct AttrMatcher: Equatable, Sendable {
        public let name: String // without the "data-" prefix
        public let op: Int
        public let flags: Int
        public let namespace: Int
        public let value: String? // nil for ATTR_EXISTS

        public init(name: String, op: Int, value: String?, flags: Int = 0, namespace: Int = 0) {
            self.name = name
            self.flags=flags; self.namespace=namespace
            self.op = op
            self.value = value
        }
    }

    public struct RelativeSelector: Equatable, Sendable {
        public let leadingCombinator: Int
        public let chain: [Compound]

        public init(leadingCombinator: Int, chain: [Compound]) {
            self.leadingCombinator = leadingCombinator
            self.chain = chain
        }
    }

    public indirect enum FunctionalPseudo: Equatable, Sendable {
        case isAny([[Compound]])
        case whereAny([[Compound]])
        case not([[Compound]])
        case has([RelativeSelector])
    }

    /// One compound selector of a right-to-left chain.
    public struct StructuralTest: Equatable, Sendable {
        public let kind: Int
        public let negated: Bool
        public let a: Int32
        public let b: Int32
        public init(kind: Int, negated: Bool = false, a: Int32, b: Int32) {
            self.kind=kind; self.negated=negated; self.a=a; self.b=b
        }
    }

    public struct Compound: Equatable, Sendable {
        public let combinatorToRight: Int
        public let tagMatch: Int
        public let pseudoFlags: Int
        public let classes: [String]
        public let attrs: [AttrMatcher]
        public let structuralTests: [StructuralTest]
        public let functionalPseudos: [FunctionalPseudo]

        public init(
            combinatorToRight: Int,
            tagMatch: Int,
            pseudoFlags: Int,
            classes: [String],
            attrs: [AttrMatcher],
            functionalPseudos: [FunctionalPseudo] = [],
            structuralTests: [StructuralTest] = []
        ) {
            self.structuralTests=structuralTests
            self.combinatorToRight = combinatorToRight
            self.tagMatch = tagMatch
            self.pseudoFlags = pseudoFlags
            self.classes = classes
            self.attrs = attrs
            self.functionalPseudos = functionalPseudos
        }
    }

    public enum CompareOp: Equatable, Sendable {
        case lt
        case le
        case gt
        case ge
        case eq

        public func evaluate(_ lhs: Double, _ rhs: Double) -> Bool {
            switch self {
            case .lt: return lhs < rhs
            case .le: return lhs <= rhs
            case .gt: return lhs > rhs
            case .ge: return lhs >= rhs
            case .eq: return abs(lhs - rhs) < 1e-6
            }
        }
    }

    public indirect enum MediaCondition: Equatable, Sendable {
        case always
        case never
        case not(MediaCondition)
        case all([MediaCondition])
        case any([MediaCondition])
        case widthRange(op: CompareOp, px: Double)
        case heightRange(op: CompareOp, px: Double)
        case aspectRatio(op: CompareOp, num: Double, den: Double)
        case orientationPortrait(Bool)
        case colorSchemeDark(Bool)
        case hoverCapable(Bool)
        case requirements(Int)

        public func matches(_ v: ViewportContext) -> Bool {
            switch self {
            case .always:
                return true
            case .never:
                return false
            case .not(let inner):
                return !inner.matches(v)
            case .all(let items):
                for item in items where !item.matches(v) { return false }
                return true
            case .any(let items):
                for item in items where item.matches(v) { return true }
                return false
            case .widthRange(let op, let px):
                return op.evaluate(Double(v.widthDp), px)
            case .heightRange(let op, let px):
                return op.evaluate(Double(v.heightDp), px)
            case .aspectRatio(let op, let num, let den):
                if v.widthDp <= 0 || v.heightDp <= 0 || num <= 0 || den <= 0 { return false }
                return op.evaluate(Double(v.widthDp) * den, Double(v.heightDp) * num)
            case .orientationPortrait(let wantPortrait):
                let isPortrait = v.heightDp >= v.widthDp
                return wantPortrait == isPortrait
            case .requirements(let mask):
                return v.matchesRequirements(mask)
            case .hoverCapable(let wantHover):
                return v.hoverCapable == wantHover
            case .colorSchemeDark(let wantDark):
                return v.dark == wantDark
            }
        }
    }

    public struct Declaration: Equatable, Sendable {
        public let property: String
        public let rawValue: String
        public let important: Bool
        public let index: Int

        public init(property: String, rawValue: String, important: Bool, index: Int) {
            self.property = property
            self.rawValue = rawValue
            self.important = important
            self.index = index
        }
    }

    public struct Rule: Equatable, Sendable {
        public let index: Int
        public let layerOrder: Int
        public let sourceOrder: UInt32
        public let specificity: UInt32
        public var mediaRequirements: Int = 0
        public var supports: CssSupports.Program = .empty
        public let mediaFlags: Int
        public let minWidth: Float
        public let maxWidth: Float
        public let mediaCondition: MediaCondition?
        public let chain: [Compound]
        public let declarations: [Declaration]

        public init(
            index: Int,
            layerOrder: Int,
            sourceOrder: UInt32,
            specificity: UInt32,
            mediaFlags: Int,
            minWidth: Float,
            maxWidth: Float,
            chain: [Compound],
            declarations: [Declaration],
            mediaCondition: MediaCondition? = nil,
            supports: CssSupports.Program = .empty
        ) {
            self.index = index
            self.layerOrder = layerOrder
            self.sourceOrder = sourceOrder
            self.specificity = specificity
            self.mediaFlags = mediaFlags
            self.minWidth = minWidth
            self.maxWidth = maxWidth
            self.mediaCondition = mediaCondition
            self.supports = supports
            self.chain = chain
            self.declarations = declarations
        }

        public var unlayered: Bool {
            layerOrder == LpCssStylesheet.UNLAYERED
        }

        /// `@media` evaluation against the viewport (CSS px == pt/dp).
        public func mediaMatches(_ v: ViewportContext) -> Bool {
            if supports.evaluate() != .yes { return false }
            if !v.matchesRequirements(mediaRequirements) { return false }
            if (mediaFlags & LpCssStylesheet.MEDIA_MIN_WIDTH) != 0 && !(v.widthDp >= minWidth) { return false }
            if (mediaFlags & LpCssStylesheet.MEDIA_MAX_WIDTH) != 0 && !(v.widthDp <= maxWidth) { return false }
            if (mediaFlags & LpCssStylesheet.MEDIA_DARK) != 0 && !v.dark { return false }
            if (mediaFlags & LpCssStylesheet.MEDIA_HOVER) != 0 && !v.hoverCapable { return false }
            if (mediaFlags & LpCssStylesheet.MEDIA_LIGHT) != 0 && v.dark { return false }
            if let cond = mediaCondition, !cond.matches(v) { return false }
            return true
        }
    }

    public struct KeyframeStop: Equatable, Sendable {
        public let offset: Float
        public let declarations: [Declaration]

        public init(offset: Float, declarations: [Declaration]) {
            self.offset = offset
            self.declarations = declarations
        }
    }

    public struct Keyframes: Equatable, Sendable {
        public let name: String
        public let stops: [KeyframeStop]

        public init(name: String, stops: [KeyframeStop]) {
            self.name = name
            self.stops = stops
        }
    }

    public let version: Int
    public let flags: Int
    public let keyframesCount: UInt32
    public let strings: [String]
    public let rules: [Rule]
    public let keyframes: [Keyframes]
    public let properties: [String: PropertyRegistration]
    public let byteLength: Int

    public init(
        version: Int = VERSION,
        flags: Int = 0,
        keyframesCount: UInt32? = nil,
        strings: [String] = [],
        rules: [Rule],
        keyframes: [Keyframes] = [],
        properties: [String: PropertyRegistration] = [:],
        byteLength: Int = 0
    ) {
        self.version = version
        self.flags = flags
        self.keyframesCount = keyframesCount ?? UInt32(clamping: keyframes.count)
        self.strings = strings
        self.rules = rules
        self.keyframes = keyframes
        self.properties = properties
        self.byteLength = byteLength
    }

    /// Compiles raw CSS source directly into a Level 4/5 `LpCssStylesheet`.
    public static func compileCss(_ cssSource: String) -> LpCssStylesheet {
        CssStylesheetCompiler.compileStylesheet(cssSource)
    }

    /// An empty stylesheet (UA defaults only).
    public static func empty() -> LpCssStylesheet {
        LpCssStylesheet(
            version: VERSION,
            flags: 0,
            keyframesCount: 0,
            strings: [],
            rules: [],
            keyframes: [],
            properties: [:],
            byteLength: 0
        )
    }

    /// Lookup `@keyframes` by name (last definition in cascade order wins), or nil.
    public func keyframes(named name: String) -> Keyframes? {
        for kf in keyframes.reversed() where kf.name == name {
            return kf
        }
        return nil
    }

    /// Distinct declared layer orders (excluding unlayered), ascending.
    public func layerOrders() -> [Int] {
        var out: [Int] = []
        for r in rules where !r.unlayered && !out.contains(r.layerOrder) {
            out.append(r.layerOrder)
        }
        out.sort()
        return out
    }

    public static func parse(_ data: Data) throws -> LpCssStylesheet {
        try parse([UInt8](data))
    }

    public static func parse(_ bytes: [UInt8]) throws -> LpCssStylesheet {
        if bytes.count < HEADER_BYTES {
            throw FormatError(message: "truncated header", offset: 0)
        }
        var r = Reader(bytes: bytes)
        let magic = try r.u32("magic")
        if magic != MAGIC {
            throw FormatError(message: "bad magic", offset: 0)
        }
        let version = try r.u16("version")
        if version != VERSION {
            throw FormatError(message: "unsupported version \(version)", offset: 4)
        }
        let flags = try r.u16("flags")
        if flags & ~(63 | 128 | 256) != 0 {
            throw FormatError(message: "non-zero header flags \(flags)", offset: 6)
        }
        let stringCount = try r.u32("stringCount")
        let ruleCount = try r.u32("ruleCount")
        let kfCount = try r.u32("keyframesCount")
        let reserved = try r.u32("reserved")
        if flags & 1 == 0 && reserved != 0 {
            throw FormatError(message: "non-zero reserved header word", offset: 20)
        }

        if Int64(stringCount) * 2 > Int64(bytes.count - HEADER_BYTES) {
            throw FormatError(message: "impossible stringCount", offset: 8)
        }
        var strings: [String] = []
        strings.reserveCapacity(Int(stringCount))
        for _ in 0..<stringCount {
            let at = r.off
            let len = try r.u16("string length")
            try r.need(len, "string bytes")
            let s = try strictUTF8(bytes, start: r.off, length: len, errorAt: at)
            strings.append(s)
            r.off += len
        }

        // Smallest rule: 2+4+4+1+4+4+1 header, one 5-byte compound, declCount u16 = 27 bytes.
        if Int64(ruleCount) * 27 > Int64(bytes.count - r.off) {
            throw FormatError(message: "impossible ruleCount", offset: 12)
        }
        var rules: [Rule] = []
        rules.reserveCapacity(Int(ruleCount))
        var lastOrder: Int64 = -1
        for i in 0..<Int(ruleCount) {
            let at = r.off
            let layer = try r.u16("layerOrder")
            let source = try r.u32("sourceOrder")
            if source >= ruleCount {
                throw FormatError(message: "sourceOrder \(source) >= ruleCount", offset: at + 2)
            }
            if Int64(source) < lastOrder {
                throw FormatError(message: "rule table not sorted by sourceOrder", offset: at + 2)
            }
            lastOrder = Int64(source)
            let spec = try r.u32("specificity")
            let media = try r.u8("mediaFlags")
            if (media & ~0x1F) != 0 {
                throw FormatError(message: "unknown mediaFlags bits \(media)", offset: r.off - 1)
            }
            let minW = try r.f32("minWidthPx")
            let maxW = try r.f32("maxWidthPx")
            if ((media & MEDIA_MIN_WIDTH) != 0 && minW.isNaN) || ((media & MEDIA_MAX_WIDTH) != 0 && maxW.isNaN) {
                throw FormatError(message: "NaN media width", offset: r.off - 8)
            }
            let chainLen=try r.u8("chainLen")
            if chainLen<1 { throw FormatError(message:"empty selector chain",offset:r.off-1) }
            var budget=0
            let chain=try readChain(&r,strings:strings,flags:flags,length:chainLen,budget:&budget,depth:0,inHas:false,argument:false)
            let declCount = try r.u16("declCount")
            var decls: [Declaration] = []
            decls.reserveCapacity(declCount)
            for k in 0..<declCount {
                let propIdx = try r.u32("propNameIdx")
                let prop = try lookupString(strings, idx: propIdx, at: r.off - 4)
                let rawIdx = try r.u32("rawValIdx")
                let raw = try lookupString(strings, idx: rawIdx, at: r.off - 4)
                let imp = try r.u8("important")
                if imp > 1 {
                    throw FormatError(message: "important must be 0 or 1", offset: r.off - 1)
                }
                if prop.isEmpty {
                    throw FormatError(message: "empty property name", offset: r.off - 9)
                }
                decls.append(Declaration(property: prop, rawValue: raw, important: imp == 1, index: k))
            }
            rules.append(
                Rule(
                    index: i,
                    layerOrder: layer,
                    sourceOrder: source,
                    specificity: spec,
                    mediaFlags: media,
                    minWidth: minW,
                    maxWidth: maxW,
                    chain: chain,
                    declarations: decls
                )
            )
        }

        if Int64(kfCount) * 12 > Int64(bytes.count - r.off) {
            throw FormatError(message: "impossible keyframesCount", offset: 16)
        }
        var kfList: [Keyframes] = []
        kfList.reserveCapacity(Int(kfCount))
        for _ in 0..<kfCount {
            let nameIdx = try r.u32("keyframesNameIdx")
            let name = try lookupString(strings, idx: nameIdx, at: r.off - 4)
            if name.isEmpty {
                throw FormatError(message: "empty keyframes name", offset: r.off - 4)
            }
            let stopCount = try r.u16("stopCount")
            if stopCount < 1 {
                throw FormatError(message: "empty @keyframes", offset: r.off - 2)
            }
            var stops: [KeyframeStop] = []
            stops.reserveCapacity(stopCount)
            var prevOff: Float = -1.0
            for _ in 0..<stopCount {
                let stopOff = try r.f32("stopOffset")
                if stopOff.isNaN || stopOff < 0.0 || stopOff > 1.0 || stopOff < prevOff {
                    throw FormatError(message: "bad keyframe stop offset \(stopOff)", offset: r.off - 4)
                }
                prevOff = stopOff
                let declCount = try r.u16("stopDeclCount")
                var decls: [Declaration] = []
                decls.reserveCapacity(declCount)
                for k in 0..<declCount {
                    let propIdx = try r.u32("propNameIdx")
                    let prop = try lookupString(strings, idx: propIdx, at: r.off - 4)
                    let rawIdx = try r.u32("rawValIdx")
                    let raw = try lookupString(strings, idx: rawIdx, at: r.off - 4)
                    let imp = try r.u8("important")
                    if imp > 1 {
                        throw FormatError(message: "important must be 0 or 1", offset: r.off - 1)
                    }
                    if prop.isEmpty {
                        throw FormatError(message: "empty property name", offset: r.off - 9)
                    }
                    decls.append(Declaration(property: prop, rawValue: raw, important: imp == 1, index: k))
                }
                stops.append(KeyframeStop(offset: stopOff, declarations: decls))
            }
            kfList.append(Keyframes(name: name, stops: stops))
        }

        let registrationCount = flags & 1 != 0 ? reserved : 0
        if UInt64(registrationCount) * 13 > UInt64(bytes.count - r.off) {
            throw FormatError(message: "impossible registrationCount", offset: 20)
        }
        var registrations: [String: PropertyRegistration] = [:]
        for _ in 0..<registrationCount {
            let name = try lookupString(strings, idx: r.u32("registrationNameIdx"), at: r.off - 4)
            let syntax = try lookupString(strings, idx: r.u32("registrationSyntaxIdx"), at: r.off - 4)
            let inherits = try r.u8("registrationInherits")
            let initialIdx = try r.u32("registrationInitialIdx")
            let initial = initialIdx == UInt32.max ? nil : try lookupString(strings, idx: initialIdx, at: r.off - 4)
            if !name.hasPrefix("--") || name.count < 3 || syntax.isEmpty || inherits > 1 || (syntax != "*" && initial == nil) {
                throw FormatError(message: "invalid property registration", offset: r.off - 13)
            }
            registrations[name] = PropertyRegistration(name: name, syntax: syntax, inherits: inherits == 1, initialValue: initial)
        }

        if flags & 2 != 0 {
            if UInt64(rules.count) * 4 > UInt64(bytes.count - r.off) {
                throw FormatError(message: "truncated media requirement vector", offset: r.off)
            }
            for i in rules.indices {
                let mask = try r.u32("mediaRequirements")
                if mask & ~0x3fff != 0 { throw FormatError(message: "unknown media requirement bits", offset: r.off - 4) }
                rules[i].mediaRequirements = Int(mask)
            }
        }

        if flags & 16 != 0 {
            for i in rules.indices {
                let count = Int(try r.u16("supportsCount"))
                if count > 256 { throw FormatError(message: "supports instruction limit", offset: r.off - 2) }
                var code: [CssSupports.Instruction] = []
                for _ in 0..<count {
                    let opcode = Int(try r.u8("supportsOpcode"))
                    var property = "", value = ""
                    if opcode == 1 || opcode == 5 || opcode == 6 {
                        property = try lookupString(strings, idx: r.u32("supportsPropertyOrRawIdx"), at: r.off - 4)
                    }
                    if opcode == 1 { value = try lookupString(strings, idx: r.u32("supportsValueIdx"), at: r.off - 4) }
                    code.append(CssSupports.Instruction(opcode, property, value))
                }
                do { rules[i].supports = try CssSupports.Program(code) }
                catch { throw FormatError(message: "invalid supports program", offset: r.off) }
            }
        }
        if flags & 128 != 0 {
            if flags & 1 == 0 || registrationCount == 0 {
                throw FormatError(message: "registration descriptors require registrations", offset: 6)
            }
            for _ in 0..<registrationCount {
                let count = Int(try r.u16("descriptorCount"))
                if count == 0xffff { continue }
                for _ in 0..<count {
                    let prop = try lookupString(strings, idx: r.u32("descriptorPropIdx"), at: r.off - 4)
                    _ = try lookupString(strings, idx: r.u32("descriptorValIdx"), at: r.off - 4)
                    let imp = try r.u8("descriptorImportant")
                    if prop.isEmpty || imp > 1 {
                        throw FormatError(message: "invalid registration descriptor", offset: r.off - 9)
                    }
                }
            }
        }
        if r.off != bytes.count {
            throw FormatError(message: "trailing bytes after rule table", offset: r.off)
        }
        return LpCssStylesheet(
            version: version,
            flags: flags,
            keyframesCount: kfCount,
            strings: strings,
            rules: rules,
            keyframes: kfList,
            properties: registrations,
            byteLength: bytes.count
        )
    }

    private static func readChain(_ r: inout Reader, strings:[String], flags:Int, length chainLen:Int, budget:inout Int, depth:Int, inHas:Bool, argument:Bool) throws -> [Compound] {
            var chain: [Compound] = []
            chain.reserveCapacity(chainLen)
            for c in 0..<chainLen {
                budget += 1
                if budget>4096 { throw FormatError(message:"selector compound budget",offset:r.off) }
                let cat = r.off
                let comb = try r.u8("combinator")
                if c == 0 ? (comb != COMB_TARGET) : (comb < COMB_DESCENDANT || comb > (flags & 36 != 0 ? COMB_SUBSEQUENT_SIBLING : COMB_CHILD)) {
                    throw FormatError(message: "bad combinatorToRight \(comb) for chain[\(c)]", offset: cat)
                }
                let tag = try r.u8("tagMatch")
                if !TagKind.isValidMatch(tag) {
                    throw FormatError(message: "bad tagMatch \(tag)", offset: cat + 1)
                }
                let pseudo = try r.u8("pseudoFlags")
                if pseudo & PseudoBits.PLACEHOLDER != 0 && flags & 8 == 0 {
                    throw FormatError(message:"placeholder requires header flag 8",offset:cat+2)
                }
                if (pseudo & ~0x7F) != 0 {
                    throw FormatError(message: "unknown pseudoFlags bits \(pseudo)", offset: cat + 2)
                }
                if (pseudo & 0x70).nonzeroBitCount > 1 {
                    throw FormatError(message: "conflicting pseudo-element bits \(pseudo)", offset: cat + 2)
                }
                if (argument || c > 0) && (pseudo & 0x70) != 0 {
                    throw FormatError(message: "pseudo-element on ancestor compound", offset: cat + 2)
                }
                let classCount = try r.u8("classCount")
                var classes: [String] = []
                classes.reserveCapacity(classCount)
                for _ in 0..<classCount {
                    let idx = try r.u32("classStrIdx")
                    classes.append(try lookupString(strings, idx: idx, at: r.off - 4))
                }
                let attrCount = try r.u8("attrCount")
                var attrs: [AttrMatcher] = []
                attrs.reserveCapacity(attrCount)
                for _ in 0..<attrCount {
                    let nameIdx = try r.u32("attrNameIdx")
                    let name = try lookupString(strings, idx: nameIdx, at: r.off - 4)
                    let op = try r.u8("attrOp")
                    let valIdx = try r.u32("attrValIdx")
                    let af=flags&32 != 0 ? try r.u8("attrFlags") : 0
                    let ns=flags&32 != 0 ? try r.u8("attrNamespace") : 0
                    if name.isEmpty || af>2 || ns>1 || op>(flags&32 != 0 ? 6 : 1) || (op==0 && (valIdx != 0 || af != 0)) {
                        throw FormatError(message:"invalid attribute matcher",offset:r.off)
                    }
                    let value=op==0 ? nil : try lookupString(strings,idx:valIdx,at:r.off)
                    attrs.append(AttrMatcher(name:name,op:op,value:value,flags:af,namespace:ns))
                }
                var tests: [StructuralTest] = []
                if flags & 4 != 0 {
                    let count=try r.u8("structuralTestCount")
                    for _ in 0..<count {
                        let kind=try r.u8("structuralKind"), negated=try r.u8("structuralNegated")
                        let a=Int32(bitPattern:try r.u32("structuralA")), b=Int32(bitPattern:try r.u32("structuralB"))
                        if kind<1 || kind>6 || negated>1 || ((kind==3 || kind==6) && (a != 0 || b != 0)) {
                            throw FormatError(message:"invalid structural test",offset:r.off-10)
                        }
                        tests.append(StructuralTest(kind:kind,negated:negated==1,a:a,b:b))
                    }
                }
                var funcs: [FunctionalPseudo]=[]
                if flags&32 != 0 {
                    let count=try r.u8("predicateCount")
                    if count>32 || (count>0 && depth>=16) { throw FormatError(message:"selector predicate limit",offset:r.off-1) }
                    for _ in 0..<count {
                        let kind=try r.u8("predicateKind"),branches=try r.u8("branchCount")
                        if kind<1 || kind>4 || branches>64 || (branches==0 && kind>=3) || (kind==4 && inHas) { throw FormatError(message:"invalid selector predicate",offset:r.off-2) }
                        var absolute:[[Compound]]=[],relative:[RelativeSelector]=[]
                        for _ in 0..<branches {
                            let leading=try r.u8("branchLeading"),len=try r.u8("branchChainLen")
                            if len==0 || (kind==4 ? leading<1 || leading>4 : leading != 0) { throw FormatError(message:"invalid selector branch",offset:r.off-2) }
                            let branch=try readChain(&r,strings:strings,flags:flags,length:len,budget:&budget,depth:depth+1,inHas:inHas || kind==4,argument:true)
                            if kind==4 { relative.append(RelativeSelector(leadingCombinator:leading,chain:branch)) } else { absolute.append(branch) }
                        }
                        switch kind { case 1: funcs.append(.isAny(absolute));case 2: funcs.append(.whereAny(absolute));case 3:funcs.append(.not(absolute));default:funcs.append(.has(relative)) }
                    }
                }
                chain.append(
                    Compound(
                        combinatorToRight: comb,
                        tagMatch: tag,
                        pseudoFlags: pseudo,
                        classes: classes,
                        attrs: attrs,
                        functionalPseudos: funcs,
                        structuralTests: tests
                    )
                )
            }
        return chain
    }

    private static func lookupString(_ strings: [String], idx: UInt32, at: Int) throws -> String {
        if Int64(idx) >= Int64(strings.count) {
            throw FormatError(message: "string index \(idx) out of range", offset: at)
        }
        return strings[Int(idx)]
    }

    private static func strictUTF8(_ bytes: [UInt8], start: Int, length: Int, errorAt: Int) throws -> String {
        if length == 0 { return "" }
        var iter = bytes[start..<(start + length)].makeIterator()
        var decoder = UTF8()
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(length)
        while true {
            switch decoder.decode(&iter) {
            case .scalarValue(let scalar):
                scalars.append(scalar)
            case .emptyInput:
                return String(scalars)
            case .error:
                throw FormatError(message: "malformed UTF-8 string", offset: errorAt)
            }
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        var off: Int = 0

        mutating func need(_ n: Int, _ what: String) throws {
            if n < 0 || bytes.count - off < n {
                throw FormatError(message: "truncated \(what)", offset: off)
            }
        }

        mutating func u8(_ what: String) throws -> Int {
            try need(1, what)
            let v = Int(bytes[off])
            off += 1
            return v
        }

        mutating func u16(_ what: String) throws -> Int {
            try need(2, what)
            let v = Int(bytes[off]) | (Int(bytes[off + 1]) << 8)
            off += 2
            return v
        }

        mutating func u32(_ what: String) throws -> UInt32 {
            try need(4, what)
            let v = UInt32(bytes[off])
                | (UInt32(bytes[off + 1]) << 8)
                | (UInt32(bytes[off + 2]) << 16)
                | (UInt32(bytes[off + 3]) << 24)
            off += 4
            return v
        }

        mutating func f32(_ what: String) throws -> Float {
            Float(bitPattern: try u32(what))
        }
    }
}
