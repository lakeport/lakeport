import Foundation
import CoreFoundation
import AVFoundation
#if canImport(UIKit)
import UIKit
import PhotosUI
import UniformTypeIdentifiers
#else
import AppKit
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

public final class AttachmentBridge: NSObject {
    static let shared = AttachmentBridge()
    #if canImport(UIKit)
    public static var presentationProvider: (() -> UIViewController?)?
    private var picker: AttachmentPicker?
    #endif
    private var store: AttachmentStore?
    private var readPending = Set<String>()
    private let pendingLock = NSLock()
    private override init() {
        super.init()
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            store = try AttachmentStore(root: support.appendingPathComponent((Bundle.main.bundleIdentifier ?? "lakeport") + "/attachments-v1", isDirectory: true))
        } catch { store = nil }
    }
    static func registerView() {
        LakeportPluginRegistry.shared.registerView(type: "dev.lakeport.media.attachment-host", create: { _ in AttachmentHostView() }, update: { _, _ in })
    }
    // Package-internal audio operations use the same opaque owner/quota store.
    // No filesystem URL crosses the plugin payload boundary.
    func audioStore() throws -> AttachmentStore {
        guard let store = store else { throw AttachmentStore.Failure.missing }
        return store
    }
    func subscribe(emit: @escaping (String) -> Void, fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        guard let store = store else { fail(.init(code: .unavailable, message: "Private attachment directory unavailable")); return nil }
        let owner = store.createOwner()
        emit(MediaDevicePlugin.json(["owner": owner]))
        return {
            store.revoke(owner)
            #if canImport(UIKit)
            DispatchQueue.main.async { if self.picker?.owner == owner { self.picker?.cancel(); self.picker = nil } }
            #endif
        }
    }
    func mediaURL(owner: String, handle: String) throws -> URL {
        guard let store = store else { throw AttachmentStore.Failure.missing }
        return try store.mediaURL(owner: owner, handle: handle)
    }
    func subscribeMedia(emit: @escaping (String) -> Void, fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        var owner: String?
        guard let cancel = subscribe(emit: { ready in
            if let data = ready.data(using: .utf8), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let token = value["owner"] as? String {
                owner = token; MediaViewHub.shared.activate(token, emit: emit); emit(ready)
            } else { fail(.init(code: .runtimeError, message: "Invalid native media owner")) }
        }, fail: fail) else { return nil }
        return { if let owner = owner { MediaViewHub.shared.revoke(owner) }; cancel() }
    }
    func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        // Read registration happens before queueing: at most one outstanding bounded read per owner.
        let p: [String: Any]
        do { p = try MediaDevicePlugin.args(payload) } catch { completion(.failure(.init(code: .invalidArgs, message: "Invalid attachment JSON"))); return }
        guard let owner = p["owner"] as? String else { completion(.failure(.init(code: .invalidArgs, message: "owner required"))); return }
        if method == "attachment.read.v1" {
            pendingLock.lock()
            let inserted = readPending.insert(owner).inserted
            pendingLock.unlock()
            guard inserted else { completion(.failure(.init(code: .unavailable, message: "One attachment read is already pending"))); return }
        }
        DispatchQueue.main.async {
            defer { if method == "attachment.read.v1" { self.pendingLock.lock(); self.readPending.remove(owner); self.pendingLock.unlock() } }
            do {
                guard let store = self.store else { throw AttachmentStore.Failure.missing }
                func str(_ key: String) throws -> String {
                    guard let s = p[key] as? String else { throw AttachmentStore.Failure.invalid }; return s
                }
                var out: Any = [:]
                switch method {
                case "attachment.import.v1":
                    let encoded = try str("base64")
                    guard encoded.utf8.count <= 43692, let data = Data(base64Encoded: encoded), data.count <= 32768,
                        let mime = p["mime"] as? String, ["image/png", "image/jpeg"].contains(mime) else { throw AttachmentStore.Failure.invalid }
                    #if canImport(UIKit)
                    guard UIImage(data: data) != nil else { throw AttachmentStore.Failure.invalid }
                    #else
                    guard NSImage(data: data) != nil else { throw AttachmentStore.Failure.invalid }
                    #endif
                    out = try store.add(owner: owner, data: data, mime: mime, name: str("name"))
                case "attachment.read.v1":
                    guard let offsetNumber = p["offset"] as? NSNumber, let maxNumber = p["maxBytes"] as? NSNumber,
                        CFGetTypeID(offsetNumber) != CFBooleanGetTypeID(), CFGetTypeID(maxNumber) != CFBooleanGetTypeID(),
                        offsetNumber.doubleValue.rounded() == offsetNumber.doubleValue,
                        maxNumber.doubleValue.rounded() == maxNumber.doubleValue,
                        maxNumber.intValue <= 24576 else { throw AttachmentStore.Failure.invalid }
                    let offset = offsetNumber.intValue, max = maxNumber.intValue
                    out = try store.read(owner: owner, handle: str("handle"), offset: offset, maxBytes: max)
                case "attachment.release.v1": try store.release(owner: owner, handle: str("handle"))
                case "attachment.persist.v1": out = ["id": try store.persist(owner: owner, handle: str("handle"))]
                case "attachment.restore.v1": out = try store.restore(owner: owner, id: str("id"))
                case "attachment.draft.save.v1":
                    let text = try str("text")
                    guard text.utf8.count <= 8192 else { throw AttachmentStore.Failure.quota }
                    try store.saveDraft(owner: owner, text: text, attachment: p["attachment"] as? String)
                case "attachment.draft.load.v1": out = try store.loadDraft(owner: owner)
                case "attachment.pick.v1":
                    // Validate the owner before presenting or reading any selected bytes.
                    _ = try store.loadDraft(owner: owner)
                    let source = try str("source")
                    guard ["camera", "camera-thumbnail", "library"].contains(source) else { throw AttachmentStore.Failure.invalid }
                    #if canImport(UIKit)
                    guard UIApplication.shared.applicationState == .active,
                          let presenter = Self.presentationProvider?(), presenter.viewIfLoaded?.window != nil,
                          presenter.presentedViewController == nil, self.picker == nil else {
                        throw LakeportPluginError(code: .unavailable, message: "No resumed mounted presentation host")
                    }
                    if source.hasPrefix("camera") {
                        guard AVCaptureDevice.authorizationStatus(for: .video) != .denied && AVCaptureDevice.authorizationStatus(for: .video) != .restricted else { throw LakeportPluginError(code: .permissionDenied, message: "Camera access denied") }
                        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                            throw LakeportPluginError(code: .unavailable, message: "Camera hardware unavailable")
                        }
                        guard let usage = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String, !usage.isEmpty else {
                            throw LakeportPluginError(code: .unavailable, message: "Missing NSCameraUsageDescription")
                        }
                    }
                    let picker = AttachmentPicker(owner: owner, store: store) { result in self.picker = nil; completion(result) }
                    self.picker = picker
                    picker.present(from: presenter, camera: source.hasPrefix("camera"), thumbnail: source == "camera-thumbnail")
                    return
                    #else
                    guard source == "library" else { throw LakeportPluginError(code: .unavailable, message: "macOS camera flow unfinished; choose an image file") }
                    guard NSApp.isActive, let window = NSApp.keyWindow else { throw LakeportPluginError(code: .unavailable, message: "No foreground window") }
                    let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
                    panel.beginSheetModal(for: window) { response in
                        do {
                            guard response == .OK, let url = panel.url else { throw LakeportPluginError(code: .cancelled, message: "Selection cancelled") }
                            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
                            guard values.isSymbolicLink != true, let size = values.fileSize, size > 0, size <= 32768,
                                NSImage(contentsOf: url) != nil else { throw AttachmentStore.Failure.invalid }
                            let data = try Data(contentsOf: url)
                            let ext = url.pathExtension.lowercased()
                            guard ["png", "jpg", "jpeg"].contains(ext) else { throw AttachmentStore.Failure.invalid }
                            let mime = ext == "png" ? "image/png" : "image/jpeg"
                            completion(.success(MediaDevicePlugin.json(try store.add(owner: owner, data: data, mime: mime, name: url.lastPathComponent))))
                        } catch { completion(.failure(Self.map(error))) }
                    }
                    return
                    #endif
                default: throw LakeportPluginError(code: .notImplemented, message: "Unknown attachment method")
                }
                completion(.success(MediaDevicePlugin.json(out)))
            } catch { completion(.failure(Self.map(error))) }
        }
    }
    static func map(_ error: Error) -> LakeportPluginError {
        if let e = error as? LakeportPluginError { return e }
        if let e = error as? AttachmentStore.Failure {
            switch e {
            case .revoked: return .init(code: .cancelled, message: "Attachment owner revoked")
            case .invalid: return .init(code: .invalidArgs, message: "Invalid attachment request or corrupt file")
            case .quota: return .init(code: .unavailable, message: "Attachment quota exceeded")
            case .missing: return .init(code: .unavailable, message: "Attachment not found")
            case .busy: return .init(code: .unavailable, message: "Attachment read pending")
            }
        }
        return .init(code: .runtimeError, message: error.localizedDescription)
    }
}
#if canImport(UIKit)
private final class AttachmentHostView: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            var r: UIResponder? = self
            while let next = r?.next { if let vc = next as? UIViewController {
                AttachmentBridge.presentationProvider = { [weak vc] in vc }; break
            }; r = next }
        }
    }
}
private final class AttachmentPicker: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate, PHPickerViewControllerDelegate {
    let owner: String
    let store: AttachmentStore
    var finish: ((Result<String, LakeportPluginError>) -> Void)?
    weak var controller: UIViewController?
    var thumbnail = false
    init(owner: String, store: AttachmentStore, finish: @escaping (Result<String, LakeportPluginError>) -> Void) { self.owner = owner; self.store = store; self.finish = finish }
    func present(from: UIViewController, camera: Bool, thumbnail: Bool) {
        self.thumbnail = thumbnail
        if camera { let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = self; controller = p; from.present(p, animated: true) }
        else { var config = PHPickerConfiguration(); config.selectionLimit = 1; config.filter = .images; config.preferredAssetRepresentationMode = .current
            let p = PHPickerViewController(configuration: config); p.delegate = self; controller = p; from.present(p, animated: true) }
    }
    func complete(_ result: Result<String,LakeportPluginError>) {
        controller?.dismiss(animated: true)
        let f = finish; finish = nil; f?(result)
    }
    func cancel() { complete(.failure(.init(code: .cancelled, message: "Selection cancelled"))) }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { cancel() }
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        guard let original = info[.originalImage] as? UIImage else { complete(.failure(.init(code: .runtimeError, message: "Camera returned no image"))); return }
        let image: UIImage
        if thumbnail {
            let scale = min(1, 160 / max(original.size.width, original.size.height))
            let size = CGSize(width: original.size.width * scale, height: original.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            image = UIGraphicsImageRenderer(size: size, format: format).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }
        } else { image = original }
        guard let data = image.jpegData(compressionQuality: thumbnail ? 0.7 : 0.85), data.count <= 32768 else {
            complete(.failure(.init(code: .unavailable, message: "Photo exceeds Harbor Chat's 32KiB limit; choose the explicit 160px thumbnail action"))); return }
        save(data, mime: "image/jpeg", name: thumbnail ? "camera-thumbnail-160px.jpg" : "camera.jpg")
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        guard let first = results.first else { cancel(); return }
        first.itemProvider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
            do {
                guard let url = url else { throw error ?? AttachmentStore.Failure.missing }
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= 32768 else {
                    throw LakeportPluginError(code: .unavailable, message: "Photo exceeds Harbor Chat's initial 32KiB limit") }
                let data = try Data(contentsOf: url)
                guard UIImage(data: data) != nil, let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType, mime.hasPrefix("image/") else { throw AttachmentStore.Failure.invalid }
                DispatchQueue.main.async { self.save(data, mime: mime, name: url.lastPathComponent) }

            } catch { DispatchQueue.main.async { self.complete(.failure(AttachmentBridge.map(error))) } }
        }
    }
    func save(_ data: Data, mime: String, name: String) {
        do { complete(.success(MediaDevicePlugin.json(try store.add(owner: owner, data: data, mime: mime, name: name)))) }
        catch { complete(.failure(AttachmentBridge.map(error))) }
    }
}
#else
private final class AttachmentHostView: NSView {}
#endif
