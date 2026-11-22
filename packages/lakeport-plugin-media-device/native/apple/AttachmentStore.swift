import Foundation

/// App-private storage. No path supplied by Lean or remote payloads is ever used.
/// Owner lifetime is the attachments.v1 subscription; opaque tokens are random UUIDs.
final class AttachmentStore {
    struct Entry { let url: URL; let mime: String; let size: Int; let name: String }
    struct Owner { var files: [String: Entry] = [:]; var bytes = 0 }
    private let lock = NSRecursiveLock()
    private var owners: [String: Owner] = [:]
    let root: URL
    let quota = 16 * 1024 * 1024
    init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let values = try root.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true else { throw Failure.invalid }
    }
    enum Failure: Error { case revoked, invalid, quota, missing, busy }
    func createOwner() -> String {
        lock.lock(); defer { lock.unlock() }
        let id = UUID().uuidString; owners[id] = Owner(); return id
    }
    func revoke(_ owner: String) {
        lock.lock(); defer { lock.unlock() }
        guard let o = owners.removeValue(forKey: owner) else { return }
        for e in o.files.values { try? FileManager.default.removeItem(at: e.url) }
    }
    func descriptor(_ handle: String, _ e: Entry) -> [String: Any] {
        ["handle": handle, "mime": e.mime, "byteLength": e.size, "name": e.name]
    }
    func add(owner: String, data: Data, mime: String, name: String) throws -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        guard var o = owners[owner] else { throw Failure.revoked }
        guard !data.isEmpty, data.count <= quota - o.bytes, !mime.isEmpty, mime.count <= 128, name.count <= 255 else { throw Failure.quota }
        let id = UUID().uuidString
        let url = root.appendingPathComponent("live-" + id)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        let e = Entry(url: url, mime: mime, size: data.count, name: name)
        o.files[id] = e; o.bytes += e.size; owners[owner] = o
        return descriptor(id, e)
    }
    func entry(owner: String, handle: String) throws -> Entry {
        guard let o = owners[owner] else { throw Failure.revoked }
        guard let e = o.files[handle] else { throw Failure.missing }; return e
    }
    func mediaURL(owner: String, handle: String) throws -> URL {
        lock.lock(); defer { lock.unlock() }
        return try entry(owner: owner, handle: handle).url
    }
    func read(owner: String, handle: String, offset: Int, maxBytes: Int) throws -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        let e = try entry(owner: owner, handle: handle)
        guard offset >= 0, offset <= e.size, maxBytes > 0, maxBytes <= 65536 else { throw Failure.invalid }
        let f = try FileHandle(forReadingFrom: e.url); defer { try? f.close() }
        try f.seek(toOffset: UInt64(offset))
        let data = try f.read(upToCount: min(maxBytes, e.size - offset)) ?? Data()
        return ["base64": data.base64EncodedString(), "offset": offset, "byteLength": data.count, "eof": offset + data.count == e.size]
    }
    func release(owner: String, handle: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard var o = owners[owner] else { throw Failure.revoked }
        if let e = o.files.removeValue(forKey: handle) { o.bytes -= e.size; try FileManager.default.removeItem(at: e.url) }
        owners[owner] = o
    }
    private func persistent(_ id: String) throws -> URL {
        guard UUID(uuidString: id) != nil else { throw Failure.invalid }
        let url = root.appendingPathComponent("saved-" + id)
        if FileManager.default.fileExists(atPath: url.path) {
            guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw Failure.invalid }
        }
        return url
    }
    func persist(owner: String, handle: String) throws -> String {
        lock.lock(); defer { lock.unlock() }
        let e = try entry(owner: owner, handle: handle)
        let id = UUID().uuidString
        try Data(contentsOf: e.url).write(to: persistent(id), options: [.atomic, .completeFileProtectionUnlessOpen])
        let meta = try JSONSerialization.data(withJSONObject: ["mime": e.mime, "name": e.name, "byteLength": e.size])
        try meta.write(to: root.appendingPathComponent("meta-" + id), options: .atomic)
        return id
    }
    func restore(owner: String, id: String) throws -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        guard owners[owner] != nil else { throw Failure.revoked }
        let url = try persistent(id)
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= quota else { throw Failure.quota }
        let metaURL = root.appendingPathComponent("meta-" + id)
        guard try metaURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw Failure.invalid }
        guard let meta = try JSONSerialization.jsonObject(with: Data(contentsOf: metaURL)) as? [String: Any],
            let mime = meta["mime"] as? String, let name = meta["name"] as? String,
            let recorded = meta["byteLength"] as? Int, recorded == size else { throw Failure.invalid }
        return try add(owner: owner, data: Data(contentsOf: url), mime: mime, name: name)
    }
    func saveDraft(owner: String, text: String, attachment: String?) throws {
        lock.lock(); defer { lock.unlock() }
        guard owners[owner] != nil else { throw Failure.revoked }
        guard text.utf8.count <= 65536 else { throw Failure.quota }
        if let id = attachment { _ = try persistent(id) }
        let data = try JSONSerialization.data(withJSONObject: ["text": text, "attachment": attachment as Any? ?? NSNull()])
        try data.write(to: root.appendingPathComponent("draft-v1.json"), options: [.atomic, .completeFileProtectionUnlessOpen])
    }
    func loadDraft(owner: String) throws -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        guard owners[owner] != nil else { throw Failure.revoked }
        let url = root.appendingPathComponent("draft-v1.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return ["text": "", "attachment": NSNull()] }
        guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 131072,
              let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], obj["text"] is String else { throw Failure.invalid }
        return obj
    }
}
