import Foundation

/// Pure Swift CSS-text-to-`LpCssStylesheet` compiler supporting CSS Cascade Layers (Level 5),
/// Selectors Level 4 (`:is()`, `:where()`, `:not()`, `:has()`, `+`, `~`), Media Queries Level 4
/// (range syntax, `orientation`, `aspect-ratio`, `height`), `@property` registrations, and `@keyframes`.
public enum CssStylesheetCompiler {
    private static let tags: [String] = [
        "div", "span", "header", "section", "main", "aside", "footer", "nav",
        "h1", "h2", "h3", "p", "button", "input", "textarea"
    ]
    private static let tagRoot: Int = TagKind.MATCH_ROOT
    private static let tagAny: Int = TagKind.MATCH_ANY

    public static func compileStylesheet(_ cssSource: String) -> LpCssStylesheet {
        if cssSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LpCssStylesheet.empty()
        }
        let clean = stripComments(cssSource)
        let ast = parseNodes(clean)
        var env = WalkEnv()
        walkNodes(ast, curLayer: [], curMedia: .always, curSupports: .empty, env: &env)

        var orderedLayers: [[String]] = []
        postOrderLayers(env.layerRoots, prefix: [], out: &orderedLayers)
        var layerIndex: [String: Int] = [:]
        for (idx, path) in orderedLayers.enumerated() {
            layerIndex[joinLayerKey(path)] = idx
        }

        var rules: [LpCssStylesheet.Rule] = []
        var sourceOrder: UInt32 = 0

        for pr in env.pending {
            var layerOrder: Int = LpCssStylesheet.UNLAYERED
            if !pr.layer.isEmpty, let idx = layerIndex[joinLayerKey(pr.layer)] {
                layerOrder = min(idx, 0xFFFE)
            }
            for rawSel in splitTop(pr.selector, sep: 0x2C) {
                let sel = rawSel.trimmingCharacters(in: .whitespacesAndNewlines)
                if sel.isEmpty { continue }
                guard let parsed = parseSelectorChain(sel, allowPseudoElementOnTarget: true),
                      !parsed.compounds.isEmpty,
                      !pr.decls.isEmpty else {
                    FileHandle.standardError.write(Data(("Lakeport CSS: invalid or unimplemented selector: "+sel+"\n").utf8))
                    continue
                }
                var decls: [LpCssStylesheet.Declaration] = []
                decls.reserveCapacity(pr.decls.count)
                for (k, d) in pr.decls.enumerated() {
                    decls.append(
                        LpCssStylesheet.Declaration(
                            property: d.prop,
                            rawValue: d.val,
                            important: d.important,
                            index: k
                        )
                    )
                }
                let condOpt: LpCssStylesheet.MediaCondition? = (pr.media == .always) ? nil : pr.media
                rules.append(
                    LpCssStylesheet.Rule(
                        index: rules.count,
                        layerOrder: layerOrder,
                        sourceOrder: sourceOrder,
                        specificity: parsed.specificity,
                        mediaFlags: 0,
                        minWidth: 0,
                        maxWidth: 0,
                        chain: parsed.compounds,
                        declarations: decls,
                        mediaCondition: condOpt,
                        supports: pr.supports
                    )
                )
                sourceOrder &+= 1
            }
        }

        var kfList: [LpCssStylesheet.Keyframes] = []
        kfList.reserveCapacity(env.keyframes.count)
        for kf in env.keyframes {
            var stops: [LpCssStylesheet.KeyframeStop] = []
            stops.reserveCapacity(kf.stops.count)
            for st in kf.stops {
                let decls = st.decls.enumerated().map { idx, d in
                    LpCssStylesheet.Declaration(property: d.prop, rawValue: d.val, important: false, index: idx)
                }
                stops.append(LpCssStylesheet.KeyframeStop(offset: st.offset, declarations: decls))
            }
            kfList.append(LpCssStylesheet.Keyframes(name: kf.name, stops: stops))
        }

        return LpCssStylesheet(
            version: LpCssStylesheet.VERSION,
            flags: 0,
            keyframesCount: UInt32(clamping: kfList.count),
            strings: [],
            rules: rules,
            keyframes: kfList,
            properties: env.properties,
            byteLength: cssSource.utf8.count
        )
    }

    // MARK: - @property Syntax Validation

    public static func matchesSyntax(_ syntax: String, value: String) -> Bool {
        let v = CssParse.trim(value)
        if v.isEmpty { return false }
        let syn = CssParse.trim(syntax)
        if syn == "*" { return true }
        for branchRaw in syn.split(separator: "|", omittingEmptySubsequences: false) {
            let b = CssParse.trim(String(branchRaw))
            if b.isEmpty { continue }
            if matchesSingleSyntaxComponent(b, value: v) {
                return true
            }
        }
        return false
    }

    private static func matchesSingleSyntaxComponent(_ comp: String, value: String) -> Bool {
        let lc = CssParse.lower(comp)
        switch lc {
        case "*":
            return !value.isEmpty
        case "<length>":
            return CssParse.length(value, .NEUTRAL, allowPercent: false, allowNegative: true) != nil
        case "<percentage>":
            guard let l = CssParse.length(value, .NEUTRAL, allowPercent: true, allowNegative: true) else { return false }
            return l.dependsOnBasis && l.px == 0
        case "<length-percentage>":
            return CssParse.length(value, .NEUTRAL, allowPercent: true, allowNegative: true) != nil
        case "<number>":
            return !CssParse.number(value).isNaN
        case "<integer>":
            let n = CssParse.number(value)
            return !n.isNaN && n == floor(n)
        case "<color>":
            return CssColor.parse(value) != CssColor.INVALID
        case "<custom-ident>":
            return isCustomIdent(value)
        default:
            return value == comp
        }
    }

    private static func isCustomIdent(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        if bytes.isEmpty { return false }
        let lw = CssParse.lower(s)
        if lw == "unset" || lw == "initial" || lw == "inherit" || lw == "revert" || lw == "revert-layer" || lw == "default" {
            return false
        }
        for (idx, b) in bytes.enumerated() {
            if idx == 0 && CssParse.isASCIIDigit(b) { return false }
            if !CssParse.isIdentChar(b) { return false }
        }
        return true
    }

    // MARK: - AST & Tokenizer (UTF-8 byte-indexed)

    private struct DeclSpec {
        let prop: String
        let val: String
        let important: Bool
    }

    private enum CssNode {
        case style(selector: String, decls: [DeclSpec])
        case atRule(name: String, prelude: String, inner: String, kids: [CssNode]?)
    }

    @inline(__always)
    private static func isAsciiWs(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C
    }

    private static func stripComments(_ s: String) -> String {
        let bytes = Array(s.utf8)
        let n = bytes.count
        var out: [UInt8] = []
        out.reserveCapacity(n)
        var i = 0
        while i < n {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                let q = b
                out.append(b)
                i += 1
                while i < n && bytes[i] != q {
                    if bytes[i] == 0x5C && i + 1 < n {
                        out.append(bytes[i])
                        out.append(bytes[i + 1])
                        i += 2
                    } else {
                        out.append(bytes[i])
                        i += 1
                    }
                }
                if i < n {
                    out.append(bytes[i])
                    i += 1
                }
            } else if b == 0x2F && i + 1 < n && bytes[i + 1] == 0x2A {
                i += 2
                while i + 1 < n && !(bytes[i] == 0x2A && bytes[i + 1] == 0x2F) {
                    i += 1
                }
                i = (i + 1 < n) ? (i + 2) : n
                out.append(0x20)
            } else {
                out.append(b)
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func skipQuoted(_ bytes: [UInt8], _ quoteIdx: Int) -> Int {
        let n = bytes.count
        let q = bytes[quoteIdx]
        var i = quoteIdx + 1
        while i < n && bytes[i] != q {
            i += (bytes[i] == 0x5C && i + 1 < n) ? 2 : 1
        }
        return min(n, i + 1)
    }

    private static func findMatchingBrace(_ bytes: [UInt8], _ openIdx: Int) -> Int {
        let n = bytes.count
        var depth = 1
        var i = openIdx + 1
        while i < n && depth > 0 {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                i = skipQuoted(bytes, i)
                continue
            }
            if b == 0x7B {
                depth += 1
            } else if b == 0x7D {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return n
    }

    private static func splitAtHeader(_ head: String) -> (String, String) {
        let bytes = Array(head.utf8)
        let n = bytes.count
        var i = 1
        while i < n && !isAsciiWs(bytes[i]) && bytes[i] != 0x28 && bytes[i] != 0x7B {
            i += 1
        }
        let name = CssParse.lower(String(decoding: bytes[1..<i], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        let prel = String(decoding: bytes[i..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (name, prel)
    }

    private static func parseNodes(_ s: String) -> [CssNode] {
        let bytes = Array(s.utf8)
        let n = bytes.count
        var out: [CssNode] = []
        var i = 0
        while i < n {
            while i < n && isAsciiWs(bytes[i]) { i += 1 }
            if i >= n { break }
            if bytes[i] == 0x3B {
                i += 1
                continue
            }
            let headStart = i
            var paren = 0
            var bracket = 0
            while i < n {
                let b = bytes[i]
                if b == 0x22 || b == 0x27 {
                    i = skipQuoted(bytes, i)
                    continue
                }
                if b == 0x28 { paren += 1 }
                else if b == 0x29 && paren > 0 { paren -= 1 }
                else if b == 0x5B { bracket += 1 }
                else if b == 0x5D && bracket > 0 { bracket -= 1 }
                else if paren == 0 && bracket == 0 && (b == 0x7B || b == 0x3B) {
                    break
                }
                i += 1
            }
            let head = String(decoding: bytes[headStart..<i], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if i < n && bytes[i] == 0x3B {
                i += 1
                if head.hasPrefix("@") {
                    let (atName, prel) = splitAtHeader(head)
                    out.append(.atRule(name: atName, prelude: prel, inner: "", kids: nil))
                }
                continue
            }
            if i >= n || bytes[i] != 0x7B { break }
            let blockStart = i + 1
            let blockEnd = findMatchingBrace(bytes, i)
            let inner = String(decoding: bytes[blockStart..<blockEnd], as: UTF8.self)
            i = min(n, blockEnd + 1)

            if head.hasPrefix("@") {
                let (atName, prel) = splitAtHeader(head)
                if atName == "layer" || atName == "media" || atName == "supports" || atName == "keyframes" || atName == "-webkit-keyframes" {
                    out.append(.atRule(name: atName, prelude: prel, inner: inner, kids: parseNodes(inner)))
                } else {
                    out.append(.atRule(name: atName, prelude: prel, inner: inner, kids: []))
                }
            } else if !head.isEmpty {
                out.append(.style(selector: head, decls: parseDeclarations(inner)))
            }
        }
        return out
    }

    private static func parseDeclarations(_ block: String) -> [DeclSpec] {
        var out: [DeclSpec] = []
        for item in splitTop(block, sep: 0x3B) {
            let t = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            let tBytes = Array(t.utf8)
            guard let colon = findTopLevelByte(tBytes, target: 0x3A), colon > 0 else { continue }
            let rawProp = String(decoding: tBytes[0..<colon], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let prop = rawProp.hasPrefix("--") ? rawProp : CssParse.lower(rawProp)
            var val = String(decoding: tBytes[(colon + 1)..<tBytes.count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            var imp = false
            let vBytes = Array(val.utf8)
            if let bang = findLastTopLevelByte(vBytes, target: 0x21) {
                let afterBang = CssParse.lower(String(decoding: vBytes[(bang + 1)..<vBytes.count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
                if afterBang == "important" {
                    imp = true
                    val = String(decoding: vBytes[0..<bang], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if !prop.isEmpty && !val.isEmpty {
                out.append(DeclSpec(prop: prop, val: val, important: imp))
            }
        }
        return out
    }

    private static func findTopLevelByte(_ bytes: [UInt8], target: UInt8) -> Int? {
        let n = bytes.count
        var paren = 0
        var bracket = 0
        var i = 0
        while i < n {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                i = skipQuoted(bytes, i)
                continue
            }
            if b == 0x28 { paren += 1 }
            else if b == 0x29 && paren > 0 { paren -= 1 }
            else if b == 0x5B { bracket += 1 }
            else if b == 0x5D && bracket > 0 { bracket -= 1 }
            else if b == target && paren == 0 && bracket == 0 { return i }
            i += 1
        }
        return nil
    }

    private static func findLastTopLevelByte(_ bytes: [UInt8], target: UInt8) -> Int? {
        let n = bytes.count
        var paren = 0
        var bracket = 0
        var last: Int?
        var i = 0
        while i < n {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                i = skipQuoted(bytes, i)
                continue
            }
            if b == 0x28 { paren += 1 }
            else if b == 0x29 && paren > 0 { paren -= 1 }
            else if b == 0x5B { bracket += 1 }
            else if b == 0x5D && bracket > 0 { bracket -= 1 }
            else if b == target && paren == 0 && bracket == 0 { last = i }
            i += 1
        }
        return last
    }

    static func splitTop(_ s: String, sep: UInt8) -> [String] {
        let bytes = Array(s.utf8)
        let n = bytes.count
        var out: [String] = []
        var paren = 0
        var bracket = 0
        var start = 0
        var i = 0
        while i < n {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                i = skipQuoted(bytes, i)
                continue
            }
            if b == 0x28 { paren += 1 }
            else if b == 0x29 && paren > 0 { paren -= 1 }
            else if b == 0x5B { bracket += 1 }
            else if b == 0x5D && bracket > 0 { bracket -= 1 }
            else if b == sep && paren == 0 && bracket == 0 {
                out.append(String(decoding: bytes[start..<i], as: UTF8.self))
                start = i + 1
            }
            i += 1
        }
        out.append(String(decoding: bytes[start..<n], as: UTF8.self))
        return out
    }

    // MARK: - @layer, @property, @media, @keyframes Walk

    private final class LayerNode {
        let name: String
        var kids: [LayerNode] = []
        init(_ name: String) { self.name = name }
    }

    private struct PendingRule {
        let layer: [String]
        let media: LpCssStylesheet.MediaCondition
        let selector: String
        let supports: CssSupports.Program
        let decls: [DeclSpec]
    }

    private struct WalkEnv {
        var layerRoots: [LayerNode] = []
        var anonCount: Int = 0
        var pending: [PendingRule] = []
        var keyframes: [(name: String, stops: [(offset: Float, decls: [DeclSpec])])] = []
        var properties: [String: LpCssStylesheet.PropertyRegistration] = [:]
    }

    private static func insertLayerPath(_ nodes: inout [LayerNode], path: [String], depth: Int) {
        if depth >= path.count { return }
        let seg = path[depth]
        if let idx = nodes.firstIndex(where: { $0.name == seg }) {
            insertLayerPath(&nodes[idx].kids, path: path, depth: depth + 1)
        } else {
            let created = LayerNode(seg)
            nodes.append(created)
            insertLayerPath(&nodes[nodes.count - 1].kids, path: path, depth: depth + 1)
        }
    }

    private static func postOrderLayers(_ nodes: [LayerNode], prefix: [String], out: inout [[String]]) {
        for n in nodes {
            var next = prefix
            next.append(n.name)
            postOrderLayers(n.kids, prefix: next, out: &out)
            out.append(next)
        }
    }

    private static func joinLayerKey(_ path: [String]) -> String {
        path.joined(separator: "\u{0000}")
    }

    private static func extendLayer(_ env: inout WalkEnv, cur: [String], rawName: String) -> [String] {
        var full = cur
        for part in rawName.split(separator: ".") {
            let t = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { full.append(t) }
        }
        insertLayerPath(&env.layerRoots, path: full, depth: 0)
        return full
    }

    private static func combineMedia(
        _ a: LpCssStylesheet.MediaCondition,
        _ b: LpCssStylesheet.MediaCondition
    ) -> LpCssStylesheet.MediaCondition {
        if a == .always { return b }
        if b == .always { return a }
        if a == .never || b == .never { return .never }
        return .all([a, b])
    }

    private static func walkNodes(
        _ nodes: [CssNode],
        curLayer: [String],
        curMedia: LpCssStylesheet.MediaCondition,
        curSupports: CssSupports.Program,
        env: inout WalkEnv
    ) {
        for node in nodes {
            switch node {
            case .style(let selector, let decls):
                env.pending.append(PendingRule(layer: curLayer, media: curMedia, selector: selector, supports: curSupports, decls: decls))
            case .atRule(let name, let prelude, let inner, let kids):
                if !curSupports.instructions.isEmpty && ["layer", "property", "keyframes", "-webkit-keyframes", "font-face"].contains(name) {
                    FileHandle.standardError.write(Data("Lakeport CSS: conditional @\(name) is not implemented\n".utf8))
                    continue
                }
                if name == "supports", let blockKids = kids {
                    guard let parsed = CssSupports.parse(prelude), let combined = try? curSupports.and(parsed) else {
                        FileHandle.standardError.write(Data("Lakeport CSS: invalid or unsupported @supports grammar/program limit: \(prelude)\n".utf8))
                        continue
                    }
                    walkNodes(blockKids, curLayer: curLayer, curMedia: curMedia, curSupports: combined, env: &env)
                } else if name == "layer" {
                    if let blockKids = kids {
                        let nextLayer: [String]
                        if prelude.isEmpty {
                            env.anonCount += 1
                            var anon = curLayer
                            anon.append("<anonymous-\(env.anonCount)>")
                            insertLayerPath(&env.layerRoots, path: anon, depth: 0)
                            nextLayer = anon
                        } else {
                            nextLayer = extendLayer(&env, cur: curLayer, rawName: prelude)
                        }
                        walkNodes(blockKids, curLayer: nextLayer, curMedia: curMedia, curSupports: curSupports, env: &env)
                    } else {
                        for nm in splitTop(prelude, sep: 0x2C) {
                            let t = nm.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !t.isEmpty { _ = extendLayer(&env, cur: curLayer, rawName: t) }
                        }
                    }
                } else if name == "media", let blockKids = kids {
                    if let parsedQueryList = parseMediaQueryList(prelude) {
                        walkNodes(blockKids, curLayer: curLayer, curMedia: combineMedia(curMedia, parsedQueryList), curSupports: curSupports, env: &env)
                    }
                } else if (name == "keyframes" || name == "-webkit-keyframes"), let blockKids = kids {
                    if let kf = collectKeyframes(prelude: prelude, kids: blockKids) {
                        env.keyframes.append(kf)
                    }
                } else if name == "property" {
                    if let reg = parsePropertyRegistration(prelude: prelude, inner: inner) {
                        env.properties[reg.name] = reg
                    }
                }
            }
        }
    }

    private static func parsePropertyRegistration(prelude: String, inner: String) -> LpCssStylesheet.PropertyRegistration? {
        let name = prelude.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.hasPrefix("--"), name.utf8.count >= 3, !name.contains(where: \.isWhitespace) else {
            return nil
        }
        let decls = parseDeclarations(inner)
        var syntaxVal: String?
        var inheritsVal: Bool?
        var initialVal: String?
        for d in decls {
            if d.important { continue }
            switch d.prop {
            case "syntax":
                let raw = d.val.trimmingCharacters(in: .whitespacesAndNewlines)
                if raw.count >= 2, let f = raw.first, let l = raw.last, (f == "\"" || f == "'"), f == l {
                    let unq = String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !unq.isEmpty { syntaxVal = unq }
                }
            case "inherits":
                let low = CssParse.lower(d.val.trimmingCharacters(in: .whitespacesAndNewlines))
                if low == "true" { inheritsVal = true }
                else if low == "false" { inheritsVal = false }
                else { return nil }
            case "initial-value":
                initialVal = CssParse.trim(d.val)
            default:
                break
            }
        }
        guard let syn = syntaxVal, let inh = inheritsVal else {
            return nil
        }
        if syn != "*" {
            guard let iv = initialVal, !ValueParser.hasVar(iv), matchesSyntax(syn, value: iv) else {
                return nil
            }
        } else if let iv = initialVal, ValueParser.hasVar(iv) {
            return nil
        }
        return LpCssStylesheet.PropertyRegistration(
            name: name,
            syntax: syn,
            inherits: inh,
            initialValue: initialVal
        )
    }

    private static func collectKeyframes(
        prelude: String,
        kids: [CssNode]
    ) -> (name: String, stops: [(offset: Float, decls: [DeclSpec])])? {
        var name = prelude.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count >= 2, let f = name.first, let l = name.last, (f == "\"" || f == "'"), f == l {
            name = String(name.dropFirst().dropLast())
        }
        if name.isEmpty || CssParse.lower(name) == "none" { return nil }
        var stops: [(offset: Float, decls: [DeclSpec], seq: Int)] = []
        var seq = 0
        for k in kids {
            guard case .style(let selector, let decls) = k else { continue }
            let kept = decls.filter { !$0.important }
            for part in splitTop(selector, sep: 0x2C) {
                let t = CssParse.lower(part.trimmingCharacters(in: .whitespacesAndNewlines))
                var off: Float
                if t == "from" {
                    off = 0
                } else if t == "to" {
                    off = 1
                } else if t.hasSuffix("%") {
                    let n = CssParse.number(String(t.dropLast()))
                    if n.isNaN || n < 0 || n > 100 { continue }
                    off = Float(n / 100.0)
                } else {
                    continue
                }
                if off == 0 { off = 0 }
                stops.append((off, kept, seq))
                seq += 1
            }
        }
        if stops.isEmpty { return nil }
        stops.sort { $0.offset != $1.offset ? $0.offset < $1.offset : $0.seq < $1.seq }
        return (name, stops.map { ($0.offset, $0.decls) })
    }

    // MARK: - Media Queries Level 4

    private static func parseMediaQueryList(_ prelude: String) -> LpCssStylesheet.MediaCondition? {
        let trimmed = prelude.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .always }
        var alts: [LpCssStylesheet.MediaCondition] = []
        for rawAlt in splitTop(trimmed, sep: 0x2C) {
            if let cond = parseMediaAlt(rawAlt) {
                alts.append(cond)
            }
        }
        if alts.isEmpty { return .never }
        if alts.count == 1 { return alts[0] }
        return .any(alts)
    }

    private enum MediaToken {
        case word(String)
        case group(String)
    }

    private static func tokenizeMedia(_ s: String) -> [MediaToken]? {
        let bytes = Array(s.utf8)
        let n = bytes.count
        var out: [MediaToken] = []
        var i = 0
        while i < n {
            while i < n && isAsciiWs(bytes[i]) { i += 1 }
            if i >= n { break }
            if bytes[i] == 0x28 {
                var depth = 1
                let start = i + 1
                i += 1
                while i < n && depth > 0 {
                    if bytes[i] == 0x22 || bytes[i] == 0x27 {
                        i = skipQuoted(bytes, i)
                        continue
                    }
                    if bytes[i] == 0x28 { depth += 1 }
                    else if bytes[i] == 0x29 { depth -= 1 }
                    i += 1
                }
                if depth != 0 { return nil }
                let inner = String(decoding: bytes[start..<(i - 1)], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                out.append(.group(inner))
            } else {
                let start = i
                while i < n && !isAsciiWs(bytes[i]) && bytes[i] != 0x28 && bytes[i] != 0x29 { i += 1 }
                if i == start { return nil }
                let word = CssParse.lower(String(decoding: bytes[start..<i], as: UTF8.self))
                out.append(.word(word))
            }
        }
        return out
    }

    private static func parseMediaAlt(_ raw: String) -> LpCssStylesheet.MediaCondition? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return .always }
        guard let toks = tokenizeMedia(s) else { return nil }
        if toks.isEmpty { return .always }
        var idx = 0
        var negateWhole = false

        var typeCondition: LpCssStylesheet.MediaCondition = .always
        if case .word(let first) = toks[0] {
            if first == "not" { negateWhole = true; idx += 1 }
            else if first == "only" { idx += 1 }
            if idx < toks.count, case .word(let mediaType) = toks[idx], mediaType != "not" {
                switch mediaType {
                case "screen": typeCondition = .requirements(1)
                case "print": typeCondition = .requirements(2)
                case "all": typeCondition = .always
                case "speech": typeCondition = .never
                default: return nil
                }
                idx += 1
                if idx < toks.count, case .word("and") = toks[idx] { idx += 1 }
            }
        }
        if idx >= toks.count { return negateWhole ? .not(typeCondition) : typeCondition }
        guard let cond = parseMediaConditionTokens(toks, from: idx) else { return nil }
        let combined: LpCssStylesheet.MediaCondition = .all([typeCondition, cond])
        return negateWhole ? .not(combined) : combined
    }

    private static func parseMediaConditionTokens(_ toks: [MediaToken], from start: Int) -> LpCssStylesheet.MediaCondition? {
        var i = start
        if i >= toks.count { return .always }
        if case .word("not") = toks[i], i + 2 == toks.count, case .group(let inner) = toks[i + 1] {
            guard let sub = parseMediaGroup(inner) else { return nil }
            return .not(sub)
        }

        var items: [LpCssStylesheet.MediaCondition] = []
        var combinator: String? = nil

        while i < toks.count {
            var itemNeg = false
            if case .word("not") = toks[i] {
                itemNeg = true
                i += 1
                if i >= toks.count { return nil }
            }
            guard case .group(let inner) = toks[i], let parsed = parseMediaGroup(inner) else {
                return nil
            }
            items.append(itemNeg ? .not(parsed) : parsed)
            i += 1
            if i < toks.count {
                guard case .word(let op) = toks[i], (op == "and" || op == "or") else {
                    return nil
                }
                if let existing = combinator, existing != op {
                    return nil
                }
                combinator = op
                i += 1
                if i >= toks.count { return nil }
            }
        }

        if items.isEmpty { return nil }
        if items.count == 1 { return items[0] }
        return combinator == "or" ? .any(items) : .all(items)
    }

    private static func parseMediaGroup(_ inner: String) -> LpCssStylesheet.MediaCondition? {
        if let feat = parseMediaFeature(inner) {
            return feat
        }
        if let toks = tokenizeMedia(inner), !toks.isEmpty {
            let hasNestedGroup = toks.contains {
                if case .group = $0 { return true }
                return false
            }
            if hasNestedGroup {
                return parseMediaConditionTokens(toks, from: 0)
            }
        }
        return nil
    }

    private static func parseMediaFeature(_ inner: String) -> LpCssStylesheet.MediaCondition? {
        let low = CssParse.lower(inner.trimmingCharacters(in: .whitespacesAndNewlines))
        if low.isEmpty { return nil }

        if let colonIdx = low.firstIndex(of: ":") {
            let feat = low[..<colonIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            let val = low[low.index(after: colonIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
            switch feat {
            case "min-width":
                guard let px = parseMediaPx(val) else { return nil }
                return .widthRange(op: .ge, px: px)
            case "max-width":
                guard let px = parseMediaPx(val) else { return nil }
                return .widthRange(op: .le, px: px)
            case "width":
                guard let px = parseMediaPx(val) else { return nil }
                return .widthRange(op: .eq, px: px)
            case "min-height":
                guard let px = parseMediaPx(val) else { return nil }
                return .heightRange(op: .ge, px: px)
            case "max-height":
                guard let px = parseMediaPx(val) else { return nil }
                return .heightRange(op: .le, px: px)
            case "height":
                guard let px = parseMediaPx(val) else { return nil }
                return .heightRange(op: .eq, px: px)
            case "min-aspect-ratio":
                guard let (num, den) = parseMediaRatio(val) else { return nil }
                return .aspectRatio(op: .ge, num: num, den: den)
            case "max-aspect-ratio":
                guard let (num, den) = parseMediaRatio(val) else { return nil }
                return .aspectRatio(op: .le, num: num, den: den)
            case "aspect-ratio":
                guard let (num, den) = parseMediaRatio(val) else { return nil }
                return .aspectRatio(op: .eq, num: num, den: den)
            case "orientation":
                if val == "portrait" { return .orientationPortrait(true) }
                if val == "landscape" { return .orientationPortrait(false) }
                return nil
            case "prefers-reduced-motion":
                if val == "reduce" { return .requirements(1 << 2) }
                if val == "no-preference" { return .requirements(1 << 3) }
                return nil
            case "pointer", "any-pointer":
                let base = feat == "pointer" ? 6 : 11
                if val == "none" { return .requirements(1 << base) }
                if val == "coarse" { return .requirements(1 << (base + 1)) }
                if val == "fine" { return .requirements(1 << (base + 2)) }
                return nil
            case "any-hover":
                if val == "hover" { return .requirements(1 << 9) }
                if val == "none" { return .requirements(1 << 10) }
                return nil
            case "hover":
                if val == "hover" { return .hoverCapable(true) }
                if val == "none" { return .hoverCapable(false) }
                return nil
            case "prefers-color-scheme":
                if val == "dark" { return .colorSchemeDark(true) }
                if val == "light" { return .colorSchemeDark(false) }
                return nil
            default:
                return nil
            }
        }

        let toks = tokenizeRange(low)
        if toks.count == 3 {
            guard let op = parseCompareOp(toks[1]) else { return nil }
            if isDimensionOrRatioFeature(toks[0]) {
                return buildSingleRange(feature: toks[0], op: op, rawVal: toks[2])
            }
            if isDimensionOrRatioFeature(toks[2]) {
                return buildSingleRange(feature: toks[2], op: flipCompareOp(op), rawVal: toks[0])
            }
        } else if toks.count == 5 && isDimensionOrRatioFeature(toks[2]) {
            guard let op1 = parseCompareOp(toks[1]),
                  let op2 = parseCompareOp(toks[3]),
                  sameRangeDirection(op1, op2),
                  let c1 = buildSingleRange(feature: toks[2], op: flipCompareOp(op1), rawVal: toks[0]),
                  let c2 = buildSingleRange(feature: toks[2], op: op2, rawVal: toks[4]) else {
                return nil
            }
            return .all([c1, c2])
        }
        return nil
    }

    private static func isDimensionOrRatioFeature(_ s: String) -> Bool {
        s == "width" || s == "height" || s == "aspect-ratio" || s == "inline-size" || s == "block-size"
    }

    private static func parseCompareOp(_ s: String) -> LpCssStylesheet.CompareOp? {
        switch s {
        case "<": return .lt
        case "<=": return .le
        case ">": return .gt
        case ">=": return .ge
        case "=": return .eq
        default: return nil
        }
    }

    private static func flipCompareOp(_ op: LpCssStylesheet.CompareOp) -> LpCssStylesheet.CompareOp {
        switch op {
        case .lt: return .gt
        case .le: return .ge
        case .gt: return .lt
        case .ge: return .le
        case .eq: return .eq
        }
    }

    private static func sameRangeDirection(_ a: LpCssStylesheet.CompareOp, _ b: LpCssStylesheet.CompareOp) -> Bool {
        let aLt = (a == .lt || a == .le)
        let bLt = (b == .lt || b == .le)
        let aGt = (a == .gt || a == .ge)
        let bGt = (b == .gt || b == .ge)
        return (aLt && bLt) || (aGt && bGt)
    }

    private static func buildSingleRange(
        feature: String,
        op: LpCssStylesheet.CompareOp,
        rawVal: String
    ) -> LpCssStylesheet.MediaCondition? {
        switch feature {
        case "width", "inline-size":
            guard let px = parseMediaPx(rawVal) else { return nil }
            return .widthRange(op: op, px: px)
        case "height", "block-size":
            guard let px = parseMediaPx(rawVal) else { return nil }
            return .heightRange(op: op, px: px)
        case "aspect-ratio":
            guard let (num, den) = parseMediaRatio(rawVal) else { return nil }
            return .aspectRatio(op: op, num: num, den: den)
        default:
            return nil
        }
    }

    private static func tokenizeRange(_ s: String) -> [String] {
        let bytes = Array(s.utf8)
        let n = bytes.count
        var toks: [String] = []
        var cur: [UInt8] = []
        var paren = 0
        var i = 0
        while i < n {
            let b = bytes[i]
            if b == 0x28 { paren += 1; cur.append(b); i += 1; continue }
            if b == 0x29 { if paren > 0 { paren -= 1 }; cur.append(b); i += 1; continue }
            if paren == 0 && (b == 0x3C || b == 0x3E || b == 0x3D) {
                let t = String(decoding: cur, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { toks.append(t) }
                cur.removeAll(keepingCapacity: true)
                if (b == 0x3C || b == 0x3E) && i + 1 < n && bytes[i + 1] == 0x3D {
                    toks.append(String(decoding: bytes[i..<(i + 2)], as: UTF8.self))
                    i += 2
                } else {
                    toks.append(String(decoding: [b], as: UTF8.self))
                    i += 1
                }
            } else {
                cur.append(b)
                i += 1
            }
        }
        let last = String(decoding: cur, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty { toks.append(last) }
        return toks
    }

    private static func parseMediaPx(_ raw: String) -> Double? {
        let s = CssParse.lower(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        if let len = CssParse.length(s, .NEUTRAL, allowPercent: false, allowNegative: true), len.isAbsolute {
            return Double(len.resolve(0))
        }
        return nil
    }

    private static func parseMediaRatio(_ raw: String) -> (Double, Double)? {
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if parts.count == 1 {
            let n = CssParse.number(parts[0])
            guard !n.isNaN, n > 0, n.isFinite else { return nil }
            return (n, 1.0)
        }
        if parts.count == 2 {
            let num = CssParse.number(parts[0])
            let den = CssParse.number(parts[1])
            guard !num.isNaN, !den.isNaN, num > 0, den > 0, num.isFinite, den.isFinite else { return nil }
            return (num, den)
        }
        return nil
    }

    // MARK: - Selectors Level 4 & Specificity

    private struct SpecTuple: Comparable {
        var a: Int = 0
        var b: Int = 0
        var c: Int = 0

        static func < (lhs: SpecTuple, rhs: SpecTuple) -> Bool {
            if lhs.a != rhs.a { return lhs.a < rhs.a }
            if lhs.b != rhs.b { return lhs.b < rhs.b }
            return lhs.c < rhs.c
        }

        static func + (lhs: SpecTuple, rhs: SpecTuple) -> SpecTuple {
            SpecTuple(a: lhs.a + rhs.a, b: lhs.b + rhs.b, c: lhs.c + rhs.c)
        }

        var packed: UInt32 {
            (UInt32(min(a, 255)) << 16) | (UInt32(min(b, 255)) << 8) | UInt32(min(c, 255))
        }
    }

    private struct ParsedSelectorChain {
        let compounds: [LpCssStylesheet.Compound]
        let specTuple: SpecTuple
        var specificity: UInt32 { specTuple.packed }
    }

    private static func parseSelectorChain(
        _ sel: String,
        allowPseudoElementOnTarget: Bool
    ) -> ParsedSelectorChain? {
        if !CssSelector.boundedText(sel) { return nil }
        let bytes = Array(sel.utf8)
        let n = bytes.count
        var rawParts: [String] = []
        var combinatorsAfter: [Int] = []
        var i = 0
        while i < n && isAsciiWs(bytes[i]) { i += 1 }
        var start = i
        var paren = 0
        var bracket = 0
        while i < n {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                i = skipQuoted(bytes, i)
                continue
            }
            if b == 0x28 { paren += 1; i += 1; continue }
            if b == 0x29 && paren > 0 { paren -= 1; i += 1; continue }
            if b == 0x5B { bracket += 1; i += 1; continue }
            if b == 0x5D && bracket > 0 { bracket -= 1; i += 1; continue }
            if paren == 0 && bracket == 0 && (isAsciiWs(b) || b == 0x3E || b == 0x2B || b == 0x7E) {
                let comp = String(decoding: bytes[start..<i], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if comp.isEmpty { return nil }
                var comb = LpCssStylesheet.COMB_DESCENDANT
                var explicitCombCount = 0
                while i < n && (isAsciiWs(bytes[i]) || bytes[i] == 0x3E || bytes[i] == 0x2B || bytes[i] == 0x7E) {
                    let cb = bytes[i]
                    if cb == 0x3E {
                        comb = LpCssStylesheet.COMB_CHILD
                        explicitCombCount += 1
                    } else if cb == 0x2B {
                        comb = LpCssStylesheet.COMB_NEXT_SIBLING
                        explicitCombCount += 1
                    } else if cb == 0x7E {
                        comb = LpCssStylesheet.COMB_SUBSEQUENT_SIBLING
                        explicitCombCount += 1
                    }
                    if explicitCombCount > 1 { return nil }
                    i += 1
                }
                if i < n {
                    rawParts.append(comp)
                    combinatorsAfter.append(comb)
                    start = i
                    continue
                } else {
                    if explicitCombCount > 0 { return nil }
                    break
                }
            }
            i += 1
        }
        if paren != 0 || bracket != 0 { return nil }
        let tail = String(decoding: bytes[start..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            rawParts.append(tail)
        }
        if rawParts.isEmpty { return nil }

        var totalSpec = SpecTuple()
        let len = rawParts.count
        if len>255 { return nil }
        var rtl: [LpCssStylesheet.Compound] = []
        rtl.reserveCapacity(len)

        for step in 0..<len {
            let idx = len - 1 - step
            let rightComb: Int = (idx == len - 1) ? LpCssStylesheet.COMB_TARGET : combinatorsAfter[idx]
            let isTarget = allowPseudoElementOnTarget && (idx == len - 1)
            guard let cp = parseCompound(rawParts[idx], isTarget: isTarget, rightCombinator: rightComb) else {
                return nil
            }
            totalSpec = totalSpec + cp.spec
            rtl.append(cp.compound)
        }
        if !CssSelector.validMetadata(rtl) {
            FileHandle.standardError.write(Data("Lakeport CSS: invalid/over-budget selector predicates\n".utf8));return nil
        }
        return ParsedSelectorChain(compounds: rtl, specTuple: totalSpec)
    }

    private static func parseRelativeSelector(_ raw: String) -> (LpCssStylesheet.RelativeSelector, SpecTuple)? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        let bytes = Array(s.utf8)
        var i = 0
        var leading = LpCssStylesheet.COMB_DESCENDANT
        if bytes[0] == 0x3E {
            leading = LpCssStylesheet.COMB_CHILD
            i = 1
        } else if bytes[0] == 0x2B {
            leading = LpCssStylesheet.COMB_NEXT_SIBLING
            i = 1
        } else if bytes[0] == 0x7E {
            leading = LpCssStylesheet.COMB_SUBSEQUENT_SIBLING
            i = 1
        }
        while i < bytes.count && isAsciiWs(bytes[i]) { i += 1 }
        if i >= bytes.count { return nil }
        let rest = String(decoding: bytes[i..<bytes.count], as: UTF8.self)
        guard let parsed = parseSelectorChain(rest, allowPseudoElementOnTarget: false) else {
            return nil
        }
        return (LpCssStylesheet.RelativeSelector(leadingCombinator: leading, chain: parsed.compounds), parsed.specTuple)
    }

    @inline(__always)
    private static func isIdentByte(_ b: UInt8) -> Bool {
        (b >= 0x61 && b <= 0x7A)
            || (b >= 0x41 && b <= 0x5A)
            || (b >= 0x30 && b <= 0x39)
            || b == 0x2D || b == 0x5F || b >= 0x80
    }

    private static func parseAnB(_ raw: String) -> (Int32,Int32)? {
        let s=CssParse.lower(CssParse.trim(raw))
        if s=="odd" { return (2,1) }; if s=="even" { return (2,0) }
        if s.range(of:"^[+-]?[0-9]+$",options:.regularExpression) != nil { return Int32(s).map { (0,$0) } }
        let regex=try! NSRegularExpression(pattern:"^([+-]?[0-9]*)n(?:\\s*([+-])\\s*([0-9]+))?$")
        let ns=s as NSString
        guard let match=regex.firstMatch(in:s,range:NSRange(location:0,length:ns.length)) else { return nil }
        let coefficient=ns.substring(with:match.range(at:1))
        let a: Int32?
        if coefficient.isEmpty || coefficient=="+" { a=1 } else if coefficient=="-" { a = -1 } else { a=Int32(coefficient) }
        guard let a else { return nil }
        if match.range(at:2).location == NSNotFound { return (a,0) }
        guard let b=Int32(ns.substring(with:match.range(at:2))+ns.substring(with:match.range(at:3))) else { return nil }
        return (a,b)
    }

    private static func unverifiedSelectorAtom(_ arg:String)->Bool {
        if arg.contains("\\") || arg.range(of:"\\|(?!=)",options:.regularExpression) != nil { return true }
        if arg.range(of:":(?:checked|enabled|indeterminate|focus-visible|focus-within|required|optional|read-only|read-write|valid|invalid|user-valid|user-invalid|default|placeholder-shown|empty|scope|lang|dir|any-link|link|visited|target|fullscreen|modal|open|defined)(?![a-zA-Z0-9_-])",options:.regularExpression) != nil { return true }
        let pattern=try! NSRegularExpression(pattern:"(?:^|[ \t\n\r\u{000C}>+~,(])([a-zA-Z][a-zA-Z0-9_-]*)")
        let ns=arg as NSString
        for match in pattern.matches(in:arg,range:NSRange(location:0,length:ns.length)) {
            let name=CssSelector.asciiLower(ns.substring(with:match.range(at:1)))
            if TagKind.fromName(name)<0 && name != "html" && name != "body" { return true }
        }
        return arg.range(of:":nth-(?:last-)?child\\([^)]* of ",options:.regularExpression) != nil
    }

    private static func parseCompound(
        _ raw: String,
        isTarget: Bool,
        rightCombinator: Int
    ) -> (compound: LpCssStylesheet.Compound, spec: SpecTuple)? {
        var tagCode = tagAny
        var pseudoFlags = 0
        var classes: [String] = []
        var attrs: [LpCssStylesheet.AttrMatcher] = []
        var functional: [LpCssStylesheet.FunctionalPseudo] = []
        var structural: [LpCssStylesheet.StructuralTest] = []
        var spec = SpecTuple()

        let bytes = Array(raw.utf8)
        let n = bytes.count
        var i = 0
        if i < n {
            let b = bytes[i]
            if b == 0x2A {
                tagCode = tagAny
                i += 1
            } else if b != 0x2E && b != 0x5B && b != 0x3A && b != 0x23 {
                let start = i
                while i < n && isIdentByte(bytes[i]) { i += 1 }
                if i == start { return nil }
                let tag = CssParse.lower(String(decoding: bytes[start..<i], as: UTF8.self))
                if tag == "html" || tag == "body" {
                    tagCode = tagRoot
                } else if let ti = tags.firstIndex(of: tag) {
                    tagCode = ti
                } else {
                    return nil
                }
                spec.c += 1
            }
        }

        while i < n {
            let b = bytes[i]
            if b == 0x23 {
                i += 1;let start=i
                while i<n && isIdentByte(bytes[i]) { i += 1 }
                if i==start { return nil }
                attrs.append(.init(name:"id",op:1,value:String(decoding:bytes[start..<i],as:UTF8.self),namespace:1));spec.a += 1
            } else if b == 0x2E {
                i += 1
                let start = i
                while i < n && isIdentByte(bytes[i]) { i += 1 }
                if i == start { return nil }
                classes.append(String(decoding: bytes[start..<i], as: UTF8.self))
                spec.b += 1
            } else if b == 0x5B {
                guard let close = findClosingBracket(bytes, i) else { return nil }
                let body = String(decoding: bytes[(i + 1)..<close], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                i = close + 1
                guard let aspec = parseAttrBody(body) else { return nil }
                attrs.append(aspec)
                spec.b += 1
            } else if b == 0x3A {
                let isElement = (i + 1 < n && bytes[i + 1] == 0x3A)
                i += isElement ? 2 : 1
                let start = i
                while i < n && isIdentByte(bytes[i]) { i += 1 }
                if i == start { return nil }
                let pName = CssParse.lower(String(decoding: bytes[start..<i], as: UTF8.self))
                if i < n && bytes[i] == 0x28 {
                    if isElement { return nil }
                    let close = ValueParser.matchParen(bytes, open: i)
                    if close < 0 { return nil }
                    let argStr = String(decoding: bytes[(i + 1)..<close], as: UTF8.self)
                    i = close + 1
                    switch pName {
                    case "nth-child", "nth-last-child", "nth-of-type", "nth-last-of-type":
                        guard let (a,b)=parseAnB(argStr) else { return nil }
                        let kind=pName == "nth-child" ? 1 : pName == "nth-last-child" ? 2 : pName == "nth-of-type" ? 4 : 5
                        structural.append(.init(kind:kind,a:a,b:b)); spec.b += 1
                    case "is", "where":
                        var chains: [[LpCssStylesheet.Compound]] = []
                        var maxSpec = SpecTuple()
                        for rawArg in splitTop(argStr, sep: 0x2C) {
                            let arg = rawArg.trimmingCharacters(in: .whitespacesAndNewlines)
                            if arg.isEmpty { continue }
                            if let sub = parseSelectorChain(arg, allowPseudoElementOnTarget: false) {
                                chains.append(sub.compounds)
                                if sub.specTuple > maxSpec {
                                    maxSpec = sub.specTuple
                                }
                            } else if unverifiedSelectorAtom(arg) {
                                FileHandle.standardError.write(Data(("Lakeport CSS: unverified functional selector atom: "+arg+"\n").utf8));return nil
                            }
                        }
                        functional.append(pName == "where" ? .whereAny(chains) : .isAny(chains))
                        if pName == "is" {
                            spec = spec + maxSpec
                        }
                    case "not":
                        let parts = splitTop(argStr, sep: 0x2C)
                        if parts.isEmpty { return nil }
                        var chains: [[LpCssStylesheet.Compound]] = []
                        var maxSpec = SpecTuple()
                        for rawArg in parts {
                            let arg = rawArg.trimmingCharacters(in: .whitespacesAndNewlines)
                            if arg.isEmpty { return nil }
                            guard let sub = parseSelectorChain(arg, allowPseudoElementOnTarget: false) else {
                                return nil
                            }
                            chains.append(sub.compounds)
                            if sub.specTuple > maxSpec {
                                maxSpec = sub.specTuple
                            }
                        }
                        if chains.isEmpty { return nil }
                        functional.append(.not(chains))
                        spec = spec + maxSpec
                    case "has":
                        let parts = splitTop(argStr, sep: 0x2C)
                        var rels: [LpCssStylesheet.RelativeSelector] = []
                        var maxSpec = SpecTuple()
                        for rawArg in parts {
                            let arg = rawArg.trimmingCharacters(in: .whitespacesAndNewlines)
                            if arg.isEmpty { return nil }
                            if let (rel, relSpec) = parseRelativeSelector(arg) {
                                rels.append(rel)
                                if relSpec > maxSpec {
                                    maxSpec = relSpec
                                }
                            } else { return nil }
                        }
                        if rels.isEmpty { return nil }
                        functional.append(.has(rels))
                        spec = spec + maxSpec
                    default:
                        return nil
                    }
                    continue
                }
                if isElement || pName == "before" || pName == "after" {
                    if !isTarget { return nil }
                    if (pseudoFlags & 0x70) != 0 { return nil }
                    if pName == "before" { pseudoFlags |= PseudoBits.BEFORE }
                    else if pName == "after" { pseudoFlags |= PseudoBits.AFTER }
                    else if isElement && pName == "placeholder" { pseudoFlags |= PseudoBits.PLACEHOLDER }
                    else { return nil }
                    spec.c += 1
                } else if ["first-child","last-child","only-child","first-of-type","last-of-type","only-of-type"].contains(pName) {
                    let kind=pName == "first-child" ? 1 : pName == "last-child" ? 2 : pName == "only-child" ? 3 : pName == "first-of-type" ? 4 : pName == "last-of-type" ? 5 : 6
                    structural.append(.init(kind:kind,a:0,b:(kind==3 || kind==6) ? 0 : 1)); spec.b += 1
                } else if pName == "root" {
                    tagCode = tagRoot
                    spec.b += 1
                } else if pName == "hover" {
                    pseudoFlags |= PseudoBits.HOVER
                    spec.b += 1
                } else if pName == "focus" || pName == "focus-visible" {
                    pseudoFlags |= PseudoBits.FOCUS
                    spec.b += 1
                } else if pName == "active" {
                    pseudoFlags |= PseudoBits.ACTIVE
                    spec.b += 1
                } else if pName == "disabled" {
                    pseudoFlags |= PseudoBits.DISABLED
                    spec.b += 1
                } else {
                    return nil
                }
            } else {
                return nil
            }
        }

        let comp = LpCssStylesheet.Compound(
            combinatorToRight: rightCombinator,
            tagMatch: tagCode,
            pseudoFlags: pseudoFlags,
            classes: classes,
            attrs: attrs,
            functionalPseudos: functional,
            structuralTests: structural
        )
        return (comp, spec)
    }

    private static func findClosingBracket(_ bytes: [UInt8], _ openIdx: Int) -> Int? {
        let n = bytes.count
        var i = openIdx + 1
        while i < n {
            let b = bytes[i]
            if b == 0x22 || b == 0x27 {
                i = skipQuoted(bytes, i)
                continue
            }
            if b == 0x5D { return i }
            i += 1
        }
        return nil
    }

    private static func parseAttrBody(_ body:String)->LpCssStylesheet.AttrMatcher? {
        let b=Array(body.utf8),n=b.count;var i=0
        while i<n && isIdentByte(b[i]) { i += 1 };if i==0 { return nil }
        let rawName=CssSelector.asciiLower(String(decoding:b[..<i],as:UTF8.self)),ns=rawName.hasPrefix("data-") ? 0 : 1
        let name=ns==0 ? String(rawName.dropFirst(5)) : rawName;if name.isEmpty { return nil }
        while i<n && isAsciiWs(b[i]) { i += 1 };if i==n { return .init(name:name,op:0,value:nil,namespace:ns) }
        var op=1;let c=b[i];i += 1
        if c != 61 { op=c==126 ? 2 : c==124 ? 3 : c==94 ? 4 : c==36 ? 5 : c==42 ? 6 : -1
            if op<0 || i>=n || b[i] != 61 { return nil };i += 1 }
        while i<n && isAsciiWs(b[i]) { i += 1 };if i==n { return nil }
        let value:String,q=b[i]
        if q==39 || q==34 {
            let end=skipQuoted(b,i);if end<=i+1 || b[end-1] != q { return nil }
            value=String(decoding:b[(i+1)..<(end-1)],as:UTF8.self);i=end
            if value.contains("\\") { return nil }
        } else { let start=i;while i<n && isIdentByte(b[i]) { i += 1 };if i==start { return nil };value=String(decoding:b[start..<i],as:UTF8.self) }
        let beforeSpace=i;while i<n && isAsciiWs(b[i]) { i += 1 };var flags=0
        if i<n { if i==beforeSpace || i+1 != n { return nil };flags=b[i]==105 || b[i]==73 ? 1 : b[i]==115 || b[i]==83 ? 2 : -1;if flags<0 { return nil } }
        return .init(name:name,op:op,value:value,flags:flags,namespace:ns)
    }

}
