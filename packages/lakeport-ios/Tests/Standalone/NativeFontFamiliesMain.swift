import Foundation

@main struct NativeFontFamiliesMain {
    static func main() throws {
        let accepted: [(String, [String])] = [
            ("", []), ("system-ui", ["system-ui"]),
            (" 'Family, One' , Family   Two, sans-serif ", ["Family, One", "Family Two", "sans-serif"]),
            (#"\49 nter, serif"#, ["Inter", "serif"]),
            (#"\000049nter"#, ["Inter"]),
            (#"'A\'B', \"Face\""#, ["A'B", "\"Face\""]),
            (#"One\,Two, Three"#, ["One,Two", "Three"]),
            (#"'\1f600 face', \d800, \110000, \0"#, ["😀face", "�", "�", "�"]),
            ("' leading and trailing '", [" leading and trailing "]),
            (#"\ leading\ "#, [" leading "]),
            ("\"\" , serif", ["", "serif"]),
            ("'Continued\\\r\nFace', serif", ["ContinuedFace", "serif"]),
            ("A\t\nB", ["A B"]),
            (#"'保留', Emoji😀"#, ["保留", "Emoji😀"])
        ]
        for (input, expected) in accepted {
            let actual = try NativeFontFamilies.decode(input)
            precondition(actual == expected, "font families \(input.debugDescription): \(actual) != \(expected)")
        }
        for input in [",a", "a,", "a,,b", "'unterminated", "tail\\", "'a' extra", "a'b'", "'line\nbreak'", "unquoted\\\nnewline"] {
            do { _ = try NativeFontFamilies.decode(input); preconditionFailure("accepted invalid font list: \(input.debugDescription)") }
            catch { /* malformed computed values refuse the private candidate */ }
        }
        let weightCases: [([Int], Int, Int?)] = [
            ([],400,nil), ([300,500],400,1), ([600,400],500,1),
            ([400,500,450],425,2), ([300,600,400],450,2),
            ([350,450],300,0), ([200,350],300,0), ([200,350],100,0),
            ([600,800],700,1), ([400,600],700,1), ([100,900],1000,1),
            ([400,400],400,0), ([500,600],500,0), ([400,900],400,0)
        ]
        for (weights,target,index) in weightCases { precondition(NativeFontFamilies.preferredWeight(in: weights,target: target) == index) }
        print("PASS 23 font-list and 14 face-weight cases: ordered/escaped/Unicode names, preserved spaces, malformed refusal, CSS directional weight selection; no Core Text execution")
    }
}
