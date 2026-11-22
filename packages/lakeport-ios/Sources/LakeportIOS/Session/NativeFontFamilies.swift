import Foundation

/// Platform font selection consumes the computed family list. This decoder
/// only separates/decodes CSS identifiers and strings; it does not cascade or
/// choose a font. Keep order, quoted commas and CSS escapes intact.
internal enum NativeFontFamilies {
    /// CSS Fonts face matching is directional, rather than absolute distance.
    /// In particular a 400 request tries 500 before 300, and 500 tries 400
    /// before 600. This chooses within a family/slant already selected by the
    /// immutable platform font environment; it never computes CSS declarations.
    static func preferredWeight(in weights: [Int], target: Int) -> Int? {
        func rank(_ weight: Int) -> (Int, Int) {
            if (400...500).contains(target) {
                if weight >= target && weight <= 500 { return (0, weight-target) }
                if weight < target { return (1, target-weight) }
                return (2, weight-500)
            }
            if target < 400 { return weight <= target ? (0, target-weight) : (1, weight-target) }
            return weight >= target ? (0, weight-target) : (1, target-weight)
        }
        return weights.indices.min {
            let a = rank(weights[$0]), b = rank(weights[$1])
            if a.0 != b.0 { return a.0 < b.0 }
            if a.1 != b.1 { return a.1 < b.1 }
            return $0 < $1
        }
    }

    static func decode(_ source: String) throws -> [String] {
        let input = Array(source.unicodeScalars)
        var index = 0, result: [String] = [], token = "", quote: UnicodeScalar?
        var afterQuote = false, pendingSpace = false
        func whitespace(_ scalar: UnicodeScalar) -> Bool { [9, 10, 12, 13, 32].contains(scalar.value) }
        func invalid() -> NSError { NSError(domain: "Lakeport.NativeFontFamilies", code: 1, userInfo: [NSLocalizedDescriptionKey: "invalid computed font-family list"]) }
        func appendToken() throws {
            guard !token.isEmpty || afterQuote else { throw invalid() }
            result.append(token); token = ""; afterQuote = false; pendingSpace = false
        }
        func append(_ scalar: UnicodeScalar) {
            if pendingSpace, !token.isEmpty { token.append(" ") }
            pendingSpace = false; token.unicodeScalars.append(scalar)
        }
        while index < input.count {
            let scalar = input[index]; index += 1
            if scalar == "\\" {
                guard !afterQuote, index < input.count else { throw invalid() }
                let next = input[index]
                if next == "\n" || next == "\r" || next.value == 12 {
                    guard quote != nil else { throw invalid() }
                    index += 1
                    if next == "\r", index < input.count, input[index] == "\n" { index += 1 }
                    continue
                }
                var number: UInt32 = 0, digits = 0
                while index < input.count && digits < 6 {
                    let v = input[index].value
                    let hex: UInt32
                    if (48...57).contains(v) { hex = v - 48 }
                    else if (65...70).contains(v) { hex = v - 55 }
                    else if (97...102).contains(v) { hex = v - 87 }
                    else { break }
                    number = number * 16 + hex; digits += 1; index += 1
                }
                if digits > 0 {
                    append(number == 0 ? "\u{fffd}" : (UnicodeScalar(number) ?? "\u{fffd}"))
                    if index < input.count, whitespace(input[index]) {
                        let wasCR = input[index] == "\r"; index += 1
                        if wasCR, index < input.count, input[index] == "\n" { index += 1 }
                    }
                } else { append(next); index += 1 }
                continue
            }
            if let active = quote {
                if scalar == active { quote = nil; afterQuote = true }
                else {
                    guard scalar != "\n", scalar != "\r", scalar.value != 12 else { throw invalid() }
                    token.unicodeScalars.append(scalar)
                }
            } else if scalar == "," { try appendToken() }
            else if afterQuote {
                guard whitespace(scalar) else { throw invalid() }
            } else if scalar == "'" || scalar == "\"" {
                guard token.isEmpty else { throw invalid() }
                pendingSpace = false; quote = scalar
            } else if whitespace(scalar) {
                pendingSpace = !token.isEmpty
            } else { append(scalar) }
        }
        guard quote == nil else { throw invalid() }
        if !source.isEmpty { try appendToken() }
        return result
    }
}
