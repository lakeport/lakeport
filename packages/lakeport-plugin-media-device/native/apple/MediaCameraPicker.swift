import Foundation
import AVFoundation
#if canImport(UIKit)
import UIKit
import PhotosUI
import UniformTypeIdentifiers
#else
import AppKit
import UniformTypeIdentifiers
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Camera Capture & Multi-File / Photo Picker — Apple (iOS & macOS) Adapter (`dev.lakeport.media-device`)
public final class MediaCameraPicker: NSObject {
    public static let shared = MediaCameraPicker()
    private override init() { super.init() }

    private static func hasCameraHardware() -> Bool {
        #if canImport(UIKit)
        return UIImagePickerController.isSourceTypeAvailable(.camera)
        #else
        return !AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices.isEmpty
        #endif
    }

    public func invoke(method: String, payload: String,
                       completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        DispatchQueue.main.async {
            do {
                let p = try MediaDevicePlugin.args(payload)
                switch method {
                case "camera.capabilities.v1":
                    let hasCam = Self.hasCameraHardware()
                    #if canImport(UIKit)
                    let backend = "UIImagePicker+PHPicker"
                    #else
                    let backend = "AVFoundation+NSOpenPanel"
                    #endif
                    completion(.success(MediaDevicePlugin.json([
                        "cameraCapture": hasCam,
                        "photoPicker": true,
                        "filePicker": true,
                        "multiSelect": true,
                        "backend": backend,
                        "note": hasCam ? "Camera hardware detected" : "No physical camera device available on this host/simulator"
                    ])))

                case "camera.capturePhoto.v1":
                    guard Self.hasCameraHardware() else {
                        throw LakeportPluginError(code: .unavailable, message: "Camera hardware unavailable on this host/simulator")
                    }
                    #if canImport(UIKit)
                    guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") is String else {
                        throw LakeportPluginError(code: .unavailable, message: "Missing NSCameraUsageDescription in Info.plist")
                    }
                    guard let rootVC = Self.topViewController() else {
                        throw LakeportPluginError(code: .unavailable, message: "No active UIViewController for camera presentation")
                    }
                    let facing = (p["facing"] as? String) ?? "back"
                    let quality = max(1, min(100, (p["quality"] as? NSNumber)?.intValue ?? 85))
                    let picker = UIImagePickerController()
                    picker.sourceType = .camera
                    if facing == "front", UIImagePickerController.isCameraDeviceAvailable(.front) {
                        picker.cameraDevice = .front
                    } else if UIImagePickerController.isCameraDeviceAvailable(.rear) {
                        picker.cameraDevice = .rear
                    }
                    let delegate = IOSImageCaptureDelegate(quality: CGFloat(quality) / 100.0, completion: completion)
                    picker.delegate = delegate
                    Self.retainedDelegate = delegate
                    rootVC.present(picker, animated: true)
                    #else
                    throw LakeportPluginError(code: .unavailable, message: "Interactive still photo capture on macOS requires a live AVCapturePhotoOutput session")
                    #endif

                case "picker.pickFiles.v1":
                    let multiple = (p["multiple"] as? Bool) ?? false
                    let maxCount = max(1, min(50, (p["maxCount"] as? NSNumber)?.intValue ?? 10))
                    let maxBytes = max(1, min(52_428_800, (p["maxBytesPerFile"] as? NSNumber)?.intValue ?? 10_485_760))
                    #if canImport(UIKit)
                    guard let rootVC = Self.topViewController() else {
                        throw LakeportPluginError(code: .unavailable, message: "No active UIViewController for file picker")
                    }
                    let accept = (p["accept"] as? [String]) ?? ["*/*"]
                    let types: [UTType] = accept.compactMap { mime in
                        if mime == "*/*" { return .item }
                        if mime == "image/*" { return .image }
                        if mime == "video/*" { return .movie }
                        if mime == "audio/*" { return .audio }
                        return UTType(mimeType: mime)
                    }
                    let docPicker = UIDocumentPickerViewController(forOpeningContentTypes: types.isEmpty ? [.item] : types, asCopy: true)
                    docPicker.allowsMultipleSelection = multiple
                    let delegate = IOSDocPickerDelegate(maxCount: maxCount, maxBytes: maxBytes, completion: completion)
                    docPicker.delegate = delegate
                    Self.retainedDelegate = delegate
                    rootVC.present(docPicker, animated: true)
                    #else
                    guard NSApp != nil else {
                        throw LakeportPluginError(code: .unavailable, message: "NSApplication UI session unavailable in headless macOS process")
                    }
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = multiple
                    let response = panel.runModal()
                    if response != .OK {
                        completion(.failure(LakeportPluginError(code: .cancelled, message: "File picker cancelled")))
                        return
                    }
                    var files: [[String: Any]] = []
                    for url in panel.urls.prefix(maxCount) {
                        let data = try Data(contentsOf: url)
                        if data.count > maxBytes { continue }
                        let ut = UTType(filenameExtension: url.pathExtension)
                        files.append([
                            "name": url.lastPathComponent,
                            "mime": ut?.preferredMIMEType ?? "application/octet-stream",
                            "byteLength": data.count,
                            "dataBase64": data.base64EncodedString()
                        ])
                    }
                    completion(.success(MediaDevicePlugin.json(["files": files])))
                    #endif

                default:
                    throw LakeportPluginError(code: .notImplemented, message: "Unknown camera/picker method \(method)")
                }
            } catch let e as LakeportPluginError {
                completion(.failure(e))
            } catch {
                completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
            }
        }
    }

    #if canImport(UIKit)
    private static var retainedDelegate: AnyObject?
    private static func topViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return nil }
        var vc = root
        while let presented = vc.presentedViewController { vc = presented }
        return vc
    }

    private final class IOSImageCaptureDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let quality: CGFloat
        let completion: (Result<String, LakeportPluginError>) -> Void
        init(quality: CGFloat, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
            self.quality = quality; self.completion = completion
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
            MediaCameraPicker.retainedDelegate = nil
            completion(.failure(LakeportPluginError(code: .cancelled, message: "Camera capture cancelled")))
        }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            MediaCameraPicker.retainedDelegate = nil
            guard let img = info[.originalImage] as? UIImage,
                  let data = img.jpegData(compressionQuality: quality) else {
                completion(.failure(LakeportPluginError(code: .runtimeError, message: "Failed to encode captured JPEG")))
                return
            }
            completion(.success(MediaDevicePlugin.json([
                "name": "capture.jpg",
                "mime": "image/jpeg",
                "byteLength": data.count,
                "width": Int(img.size.width * img.scale),
                "height": Int(img.size.height * img.scale),
                "dataBase64": data.base64EncodedString()
            ])))
        }
    }

    private final class IOSDocPickerDelegate: NSObject, UIDocumentPickerDelegate {
        let maxCount: Int
        let maxBytes: Int
        let completion: (Result<String, LakeportPluginError>) -> Void
        init(maxCount: Int, maxBytes: Int, completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
            self.maxCount = maxCount; self.maxBytes = maxBytes; self.completion = completion
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            MediaCameraPicker.retainedDelegate = nil
            completion(.failure(LakeportPluginError(code: .cancelled, message: "File picker cancelled")))
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            MediaCameraPicker.retainedDelegate = nil
            var files: [[String: Any]] = []
            for url in urls.prefix(maxCount) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), data.count <= maxBytes {
                    let ut = UTType(filenameExtension: url.pathExtension)
                    files.append([
                        "name": url.lastPathComponent,
                        "mime": ut?.preferredMIMEType ?? "application/octet-stream",
                        "byteLength": data.count,
                        "dataBase64": data.base64EncodedString()
                    ])
                }
            }
            completion(.success(MediaDevicePlugin.json(["files": files])))
        }
    }
    #endif
}
