import Foundation
@main struct AttachmentStoreTests {
    static func main() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!).appendingPathComponent("store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AttachmentStore(root: root)
        let owner = store.createOwner()
        let bytes = Data((0..<131075).map { UInt8($0 % 256) })
        let d = try store.add(owner: owner, data: bytes, mime: "image/png", name: "actual.png")
        precondition(d["path"] == nil && d["uri"] == nil)
        let handle = d["handle"] as! String
        var all = Data()
        for offset in stride(from: 0, to: bytes.count, by: 65535) {
            let r = try store.read(owner: owner, handle: handle, offset: offset, maxBytes: 65535)
            all.append(Data(base64Encoded: r["base64"] as! String)!)
        }
        precondition(all == bytes)
        do { _ = try store.read(owner: owner, handle: handle, offset: 0, maxBytes: 65537); fatalError("unbounded read") } catch AttachmentStore.Failure.invalid {}
        do { _ = try store.read(owner: store.createOwner(), handle: handle, offset: 0, maxBytes: 1); fatalError("cross owner read") } catch AttachmentStore.Failure.missing {}
        let id = try store.persist(owner: owner, handle: handle)
        try store.saveDraft(owner: owner, text: "Draft with image", attachment: id)
        store.revoke(owner)
        do { _ = try store.read(owner: owner, handle: handle, offset: 0, maxBytes: 1); fatalError("revoked read") } catch AttachmentStore.Failure.revoked {}
        let restarted = try AttachmentStore(root: root)
        let next = restarted.createOwner()
        let draft = try restarted.loadDraft(owner: next)
        precondition(draft["text"] as? String == "Draft with image" && draft["attachment"] as? String == id)
        let restored = try restarted.restore(owner: next, id: id)
        precondition(restored["byteLength"] as? Int == bytes.count)
        let live = restored["handle"] as! String
        try restarted.release(owner: next, handle: live); try restarted.release(owner: next, handle: live)
        do { _ = try restarted.restore(owner: next, id: "../../etc/passwd"); fatalError("traversal") } catch AttachmentStore.Failure.invalid {}
        do { _ = try restarted.add(owner: next, data: Data(repeating: 0, count: 16*1024*1024+1), mime: "image/png", name: "large"); fatalError("quota") } catch AttachmentStore.Failure.quota {}
        let corruptId = UUID().uuidString
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("saved-" + corruptId), withDestinationURL: root.appendingPathComponent("draft-v1.json"))
        do { _ = try restarted.restore(owner: next, id: corruptId); fatalError("symlink") } catch AttachmentStore.Failure.invalid {}
        print("Native FS: exact bounded bytes, opaque handles, cross-owner rejection, revoke, atomic persistence, restart draft restore, idempotent release, traversal/symlink and quota checks passed")
    }
}
