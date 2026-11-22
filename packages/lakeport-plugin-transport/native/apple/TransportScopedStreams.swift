import Foundation
import CoreFoundation
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Subscription-scoped resources. Native scope object + resource map authorize
/// access; supplied UUIDs only select that live object. v1 handles stay hidden.
@available(macOS 12.0, iOS 15.0, *)
final class TransportScopedStreams {
    private final class Resource {
        var handle: String?, offset = 0, pending = false
    }
    private final class Owner {
        let scope = LakeportOwnerScope()
        var resources: [String: Resource] = [:]
    }
    private let lock = NSLock()
    private var owners: [String: Owner] = [:]
    private let core: TransportPullStreams
    init(core: TransportPullStreams) { self.core = core }
    private func wire(_ value: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        guard data.count <= 60000, let raw = String(data: data, encoding: .utf8) else { throw TransportWire.invalid("SCOPED_WIRE_LIMIT") }
        return raw
    }
    private func json(_ raw: String, _ schema: String, _ keys: Set<String>) throws -> [String: Any] {
        guard raw.utf8.count <= 60000, let data = raw.data(using: .utf8),
              let value = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(value.keys) == keys, value["schema"] as? String == schema else { throw TransportWire.invalid("INVALID_SCOPED_SHAPE") }
        return value
    }
    private func integer(_ value: Any?) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue >= 0, n.doubleValue <= 9007199254740991, n.doubleValue.rounded(.down) == n.doubleValue else { return nil }
        return n.intValue
    }
    private func live(_ epoch: Any?) throws -> Owner {
        guard let epoch = epoch as? String else { throw TransportWire.invalid("INVALID_OWNER_EPOCH") }
        lock.lock(); let owner = owners[epoch]; lock.unlock()
        guard let owner = owner, !owner.scope.isClosed else { throw LakeportPluginError(code: .cancelled, message: "UNKNOWN_OR_REVOKED_OWNER") }
        return owner
    }
    private func closeHandle(_ handle: String?) {
        if let handle = handle { _ = core.invoke(method: "close.stream.v1", payload: handle) { _ in } }
    }
    private func retire(_ owner: Owner, _ id: String, _ resource: Resource) -> Bool {
        lock.lock(); let matches = owner.resources[id] === resource
        if matches { owner.resources.removeValue(forKey: id) }; let handle = resource.handle; lock.unlock()
        if matches { closeHandle(handle) }; return matches
    }
    func subscribe(payload: String, emit: @escaping (String) -> Void, fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        guard payload.isEmpty else { fail(TransportWire.invalid("OWNER_SESSION_EXPECTS_EMPTY_CONFIG")); return nil }
        let owner = Owner(), epoch = owner.scope.epoch.uuidString
        lock.lock()
        guard owners.count < 4 else { lock.unlock(); fail(.init(code: .unavailable, message: "OWNER_SESSION_LIMIT")); return nil }
        owners[epoch] = owner; lock.unlock()
        do { emit(try wire(["schema":"lakeport.http.owner/2", "ownerEpoch":epoch,
                           "maxHandles":4,"maxReadBytes":24576,"maxBufferedBytes":1048576])) }
        catch { lock.lock(); owners.removeValue(forKey: epoch); lock.unlock(); owner.scope.close(); fail(TransportWire.invalid("OWNER_ENCODING_FAILED")); return nil }
        return { [weak self] in
            self?.lock.lock(); self?.owners.removeValue(forKey: epoch); owner.resources.removeAll(); self?.lock.unlock()
            // No adapter lock held while native scope invokes cancellation.
            owner.scope.close()
        }
    }
    deinit { for owner in owners.values { owner.scope.close() } }
    func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) -> Bool {
        do {
            switch method {
            case "capabilities.scoped.stream.v2": completion(.success("http-pull-owned.v2"))
            case "open.scoped.stream.v2":
                let value = try json(payload, "lakeport.http.open/2", ["schema","ownerEpoch","request"]), owner = try live(value["ownerEpoch"])
                guard let request = value["request"] as? String else { throw TransportWire.invalid("INVALID_SCOPED_REQUEST") }
                let id = UUID().uuidString, resource = Resource()
                lock.lock()
                guard !owner.scope.isClosed else { lock.unlock(); throw LakeportPluginError(code: .cancelled, message: "OWNER_REVOKED") }
                guard owner.resources.count < 4 else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "OWNER_RESOURCE_LIMIT") }
                owner.resources[id] = resource; lock.unlock()
                // Invocation admission and resource lifetime are separate registrations.
                let terminal = owner.scope.register { completion(.failure(.init(code: .cancelled, message: "OWNER_REVOKED_UNKNOWN_OUTCOME"))) }
                core.openOwned(payload: request, owner: owner.scope) { [self] result in
                    var output = result
                    do {
                        switch result {
                        case .success(let opened):
                            let f = try TransportWire.fields(opened, 4)
                            lock.lock(); resource.handle = f[0]; let valid = owner.resources[id] === resource && !owner.scope.isClosed; lock.unlock()
                            guard valid else { closeHandle(f[0]); throw LakeportPluginError(code: .cancelled, message: "OWNER_REVOKED") }
                            var headers: [[String]] = [], rest = f[3]
                            while !rest.isEmpty { let h = try TransportWire.fields(rest, 3); headers.append([h[0],h[1]]); rest = h[2] }
                            let candidate = headers.first { $0[0].lowercased() == "content-type" }?[1] ?? ""
                            let mime = !candidate.isEmpty && candidate.utf8.count <= 255 && !candidate.contains("\r") && !candidate.contains("\n") && !candidate.contains("\0") ? candidate : "application/octet-stream"
                            let descriptor: [String: Any] = ["schema":"lakeport.resource/1","ownerEpoch":owner.scope.epoch.uuidString,"id":id,"kind":"stream","mime":mime,"byteLength":NSNull()]
                            output = .success(try wire(["schema":"lakeport.http.opened/2","resource":descriptor,"status":Int(f[1]) ?? 0,"url":f[2],"headers":headers]))
                        case .failure: _ = retire(owner, id, resource)
                        }
                    } catch let e as LakeportPluginError { _ = retire(owner,id,resource); output = .failure(e) }
                    catch { _ = retire(owner,id,resource); output = .failure(TransportWire.invalid("INVALID_CORE_RESPONSE")) }
                    if terminal.finish() { completion(output) } else { _ = retire(owner,id,resource) }
                }
            case "read.scoped.stream.v2":
                let value = try json(payload,"lakeport.resource.read/1",["schema","ownerEpoch","id","offset","maxBytes"]), owner = try live(value["ownerEpoch"])
                guard let id = value["id"] as? String, let offset = integer(value["offset"]), let count = integer(value["maxBytes"]), count > 0, count <= 24576 else { throw TransportWire.invalid("INVALID_RESOURCE_READ") }
                lock.lock()
                guard let resource = owner.resources[id], let handle = resource.handle else { lock.unlock(); throw LakeportPluginError(code: .unavailable, message: "UNKNOWN_OR_RELEASED_RESOURCE") }
                guard offset == resource.offset, !resource.pending else { lock.unlock(); throw TransportWire.invalid("INVALID_OFFSET_OR_PENDING_READ") }
                resource.pending = true; lock.unlock()
                let terminal = owner.scope.register { completion(.failure(.init(code: .cancelled, message: "OWNER_REVOKED_UNKNOWN_OUTCOME"))) }
                _ = core.invoke(method:"read.stream.v1",payload:TransportWire.join([handle,String(count)])) { [self] result in
                    var output = result, eof = false
                    do {
                        if case .success(let chunk) = result {
                            let f = try TransportWire.fields(chunk,3)
                            guard let bytes = Data(base64Encoded:f[2]), bytes.base64EncodedString() == f[2], Int(f[0]) == offset, bytes.count <= count else { throw TransportWire.invalid("INVALID_CORE_CHUNK") }
                            lock.lock(); let valid = owner.resources[id] === resource && !owner.scope.isClosed
                            if valid { resource.offset += bytes.count }; lock.unlock()
                            guard valid else { throw LakeportPluginError(code:.cancelled,message:"OWNER_REVOKED_OR_RESOURCE_RELEASED") }
                            eof = f[1] == "1"
                            output = .success(try wire(["schema":"lakeport.resource.chunk/1","ownerEpoch":owner.scope.epoch.uuidString,"id":id,"offset":offset,"dataBase64":f[2],"eof":eof]))
                        }
                    } catch let e as LakeportPluginError { output = .failure(e) }
                    catch { output = .failure(TransportWire.invalid("INVALID_CORE_CHUNK")) }
                    lock.lock(); resource.pending = false
                    // The map and terminal race are checked under the adapter gate;
                    // explicit release cannot admit a success after winning it.
                    if case .success = output, owner.resources[id] !== resource { output = .failure(.init(code:.cancelled,message:"RESOURCE_RELEASED")) }
                    let admitted = terminal.finish(); lock.unlock()
                    if eof { _ = retire(owner,id,resource) }
                    if case .failure = output { _ = retire(owner,id,resource) }
                    if admitted { completion(output) }
                }
            case "release.scoped.stream.v2":
                let value = try json(payload,"lakeport.resource.release/1",["schema","ownerEpoch","id"]), owner = try live(value["ownerEpoch"])
                guard let id = value["id"] as? String else { throw TransportWire.invalid("INVALID_RESOURCE_ID") }
                lock.lock(); let resource = owner.resources[id]; lock.unlock()
                completion(.success(resource.map { retire(owner,id,$0) ? "1" : "0" } ?? "0"))
            default: return false
            }
        } catch let e as LakeportPluginError { completion(.failure(e)) }
        catch { completion(.failure(TransportWire.invalid("INVALID_SCOPED_JSON"))) }
        return true
    }
}
