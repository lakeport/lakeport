import Foundation

@main struct NativeAppConfigurationMain {
    static func main() throws {
        let hash = String(repeating: "a",count: 64)
        let valid: [String: Any] = ["schema":"lakeport.apple-app/2","platform":"ios","name":"Starter","title":"Counter 😀","bundleId":"dev.lakeport.app",
            "runtimeAbi":5,"wireSchema":3,"moduleAbi":2,"hostEpoch":[42,1,1],"nodeCapacity":65536,"window":["width":800,"height":600],
            "stylesheet":["path":"bundle.lpcss","sha256":hash],"fonts":[["path":"fonts/Face.ttf","sha256":hash,"families":["LakeportSans","Inter"],"weight":400,"italic":false]],
            "fallbackFamily":"LakeportSans","systemFonts":false,"bufferLimits":["input":16384,"public":262144,"held":262144],
            "requirements":["native-runtime/5","wire/3","native-frame/1"]]
        func decode(_ object: [String: Any]) throws -> NativeAppConfiguration { try .decode(JSONSerialization.data(withJSONObject: object,options: [.sortedKeys])) }
        let config = try decode(valid); precondition(config.hostEpoch == [42,1,1] && config.title == "Counter 😀" && config.fonts[0].families[0] == "LakeportSans")
        var failures = 0
        func refuse(_ body: (inout [String: Any]) -> Void) throws {
            var object = valid; body(&object)
            do { _ = try decode(object); preconditionFailure("invalid native config accepted: \(object)") }
            catch { failures += 1 }
        }
        try refuse { $0["schema"] = "lakeport.ios-app/1" }
        try refuse { $0["platform"] = "web" }
        for key in ["runtimeAbi","wireSchema","moduleAbi"] { try refuse { $0[key] = 99 } }
        try refuse { $0["hostEpoch"] = [42,1] }; try refuse { $0["hostEpoch"] = [42,0,1] }; try refuse { $0["hostEpoch"] = [42,-1,1] }
        try refuse { $0["hostEpoch"] = [42,1,UInt64(UInt32.max)+1] }
        try refuse { $0["window"] = ["width":0,"height":600] }; try refuse { $0["window"] = ["width":8193,"height":600] }
        try refuse { $0["stylesheet"] = ["path":"../bundle.lpcss","sha256":hash] }
        try refuse { $0["stylesheet"] = ["path":"bundle.lpcss","sha256":hash.uppercased()] }
        try refuse { $0["fonts"] = [["path":"/etc/font.ttf","sha256":hash,"families":["Face"],"weight":400,"italic":false]] }
        try refuse { $0["fonts"] = Array(repeating: (valid["fonts"] as! [[String:Any]])[0],count: 2) }
        try refuse { $0["fonts"] = [] }; try refuse { $0["requirements"] = ["native-runtime/5","future/2"] }
        try refuse { $0["requirements"] = ["wire/3","wire/3"] }; try refuse { $0["development"] = true }
        try refuse { $0["bufferLimits"] = ["input":128,"public":55,"held":56] }
        try refuse { $0["bufferLimits"] = ["input":UInt32.max,"public":56,"held":56] }
        try refuse { $0["executeJavaScript"] = true }; try refuse { $0["window"] = ["width":800,"height":600,"fallback":"server"] }
        for path in ["", "/font.ttf", "../font.ttf", "fonts/../a.ttf", "fonts//a.ttf", "fonts/./a.ttf", "fonts/a\\b.ttf", "fonts/a:b.ttf", "fonts/a\nb.ttf"] {
            precondition(!NativeAppConfiguration.validRelativeAsset(path))
        }
        var mac = valid; mac["platform"] = "macos"; mac["fonts"] = []; mac["systemFonts"] = true; mac["fallbackFamily"] = "system-ui"
        let macConfig = try decode(mac); precondition(macConfig.platform == .macos)
        print("PASS native bootstrap configuration: two platform witnesses, \(failures) malformed/version/path/capability refusals and 9 path cases; no Apple bundle/API execution")
    }
}
