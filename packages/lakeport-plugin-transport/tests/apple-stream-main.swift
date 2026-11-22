import Foundation
@main struct StreamProbe {
    static func main() {
        let plugin = TransportPlugin(), output = NSLock()
        while let line = readLine() {
            do {
                guard let data = Data(base64Encoded: line), let wire = String(data: data, encoding: .utf8) else { fatalError("invalid probe envelope") }
                let fields = try TransportWire.fields(wire, 3)
                plugin.invoke(method: fields[1], payload: fields[2]) { result in
                    let response: String
                    switch result {
                    case .success(let body): response = TransportWire.join([fields[0], "ok", body])
                    case .failure(let e): response = TransportWire.join([fields[0], String(e.code.rawValue), e.message])
                    }
                    let bytes = Data((Data(response.utf8).base64EncodedString() + "\n").utf8)
                    output.lock(); FileHandle.standardOutput.write(bytes); output.unlock()
                }
            } catch { fatalError("invalid probe request") }
        }
    }
}
