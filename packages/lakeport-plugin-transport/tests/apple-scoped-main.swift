import Foundation
@main struct ScopedStreamProbe {
    static func main() {
        let plugin = TransportPlugin(), output = NSLock()
        var subscriptions: [String: () -> Void] = [:]
        func respond(_ id: String, _ code: String, _ body: String) {
            let wire = TransportWire.join([id,code,body])
            output.lock(); FileHandle.standardOutput.write(Data((Data(wire.utf8).base64EncodedString()+"\n").utf8)); output.unlock()
        }
        while let line = readLine() {
            do {
                guard let data = Data(base64Encoded:line), let wire = String(data:data,encoding:.utf8) else { fatalError("invalid envelope") }
                let f = try TransportWire.fields(wire,3)
                if f[1].hasPrefix("subscribe:") {
                    subscriptions[f[0]] = plugin.subscribe(event:String(f[1].dropFirst(10)),payload:f[2],
                        emit:{respond(f[0],"event",$0)}, fail:{respond(f[0],String($0.code.rawValue),$0.message)})
                } else if f[1] == "unsubscribe" {
                    subscriptions.removeValue(forKey:f[2])?(); respond(f[0],"ok","")
                } else {
                    plugin.invoke(method:f[1],payload:f[2]) { result in
                        switch result {
                        case .success(let body): respond(f[0],"ok",body)
                        case .failure(let error): respond(f[0],String(error.code.rawValue),error.message)
                        }
                    }
                }
            } catch { fatalError("invalid request") }
        }
        for close in subscriptions.values { close() }
    }
}
