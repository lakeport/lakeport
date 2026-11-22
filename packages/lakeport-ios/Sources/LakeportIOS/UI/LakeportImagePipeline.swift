import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import QuartzCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Decoded single-frame or multi-frame animated image ready for CoreAnimation / CoreGraphics presentation.
public struct LakeportDecodedImage: @unchecked Sendable {
    public let frames: [CGImage]
    public let frameDelays: [Double]
    public let totalDuration: Double

    public init(frames: [CGImage], frameDelays: [Double]) {
        self.frames = frames
        self.frameDelays = frameDelays
        self.totalDuration = frameDelays.reduce(0, +)
    }

    public var primaryImage: CGImage? {
        frames.first
    }

    public var pixelWidth: Int {
        frames.first?.width ?? 0
    }

    public var pixelHeight: Int {
        frames.first?.height ?? 0
    }

    public var isAnimated: Bool {
        frames.count > 1 && totalDuration > 0
    }

    /// Builds a discrete `CAKeyframeAnimation(keyPath: "contents")` honoring per-frame variable delays.
    /// Per QuartzCore `.discrete` specification, `keyTimes` contains `values.count + 1` entries in `[0.0, 1.0]`.
    public func makeKeyframeAnimation() -> CAKeyframeAnimation? {
        guard isAnimated, frames.count == frameDelays.count, totalDuration > 0 else {
            return nil
        }
        let anim = CAKeyframeAnimation(keyPath: "contents")
        anim.calculationMode = .discrete
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        anim.duration = totalDuration
        anim.values = frames

        var times: [NSNumber] = [NSNumber(value: 0.0)]
        times.reserveCapacity(frames.count + 1)
        var acc: Double = 0.0
        for idx in 0..<frames.count {
            if idx == frames.count - 1 {
                times.append(NSNumber(value: 1.0))
            } else {
                acc += frameDelays[idx]
                let normalized = min(1.0, max(0.0, acc / totalDuration))
                times.append(NSNumber(value: normalized))
            }
        }
        anim.keyTimes = times
        return anim
    }
}

/// Cancellation handle for an in-flight `LakeportImagePipeline.load(...)` request.
public final class LakeportImageLoadToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelAction: (() -> Void)?
    private var isCancelledFlag: Bool = false

    public init(_ cancelAction: @escaping () -> Void) {
        self.cancelAction = cancelAction
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCancelledFlag
    }

    public func cancel() {
        let action: (() -> Void)?
        lock.lock()
        if isCancelledFlag {
            action = nil
        } else {
            isCancelledFlag = true
            action = cancelAction
            cancelAction = nil
        }
        lock.unlock()
        action?()
    }
}

/// Maps `lp-fit` CSS `object-fit` values (`cover`, `contain`, `fill`, `none`, `scale-down`) onto a `CALayer`.
public enum LakeportImageFit: String, Sendable {
    case fill = "fill"
    case contain = "contain"
    case cover = "cover"
    case none = "none"
    case scaleDown = "scale-down"

    public static func parse(_ raw: String?) -> LakeportImageFit {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else {
            return .fill
        }
        return LakeportImageFit(rawValue: trimmed) ?? .fill
    }

    public func apply(to layer: CALayer, image: LakeportDecodedImage?, boxSize: CGSize) {
        switch self {
        case .cover:
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
        case .contain:
            layer.contentsGravity = .resizeAspect
        case .fill:
            layer.contentsGravity = .resize
        case .none:
            layer.contentsGravity = .center
            layer.masksToBounds = true
        case .scaleDown:
            if let img = image,
               boxSize.width > 0,
               boxSize.height > 0,
               CGFloat(img.pixelWidth) <= boxSize.width,
               CGFloat(img.pixelHeight) <= boxSize.height {
                layer.contentsGravity = .center
            } else {
                layer.contentsGravity = .resizeAspect
            }
            layer.masksToBounds = true
        }
    }
}

/// Cross-platform (`UIKit` + `AppKit`) async image loader, memory/disk cache, request coalescer,
/// EXIF `1..8` normalizer, and animated GIF/WebP/APNG keyframe extractor.
public final class LakeportImagePipeline: @unchecked Sendable {
    public static let shared = LakeportImagePipeline()

    public enum PipelineError: Error, CustomStringConvertible {
        case emptySource
        case unsupportedSource(String)
        case invalidDataUri
        case assetNotFound(String)
        case decodeFailed

        public var description: String {
            switch self {
            case .emptySource: return "Empty image src"
            case .unsupportedSource(let s): return "Unsupported image src: \(s)"
            case .invalidDataUri: return "Invalid data: image URI"
            case .assetNotFound(let p): return "Local image asset not found: \(p)"
            case .decodeFailed: return "ImageIO failed to decode image bytes"
            }
        }
    }

    private final class CacheEntry: NSObject {
        let decoded: LakeportDecodedImage
        init(_ decoded: LakeportDecodedImage) {
            self.decoded = decoded
        }
    }

    private struct CoalescedGroup {
        var callbacks: [UUID: @Sendable (Result<LakeportDecodedImage, Error>) -> Void] = [:]
        var networkTask: URLSessionDataTask?
    }

    private let memoryCache = NSCache<NSString, CacheEntry>()
    private let decodeQueue = DispatchQueue(label: "dev.lakeport.image-pipeline.decode", qos: .userInitiated, attributes: .concurrent)
    private let diskQueue = DispatchQueue(label: "dev.lakeport.image-pipeline.disk", qos: .utility)
    private let lock = NSLock()
    private var inFlight: [String: CoalescedGroup] = [:]
    private var searchDirectories: [URL] = []
    private let diskCacheDirectory: URL?
    private var urlSession: URLSession

    public init(urlSession: URLSession? = nil, diskCacheSubdirectory: String = "dev.lakeport.image-cache") {
        memoryCache.totalCostLimit = 64 * 1024 * 1024
        memoryCache.countLimit = 256

        if let s = urlSession {
            self.urlSession = s
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 20
            cfg.timeoutIntervalForResource = 60
            self.urlSession = URLSession(configuration: cfg)
        }

        if let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let dir = base.appendingPathComponent(diskCacheSubdirectory, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.diskCacheDirectory = dir
        } else {
            self.diskCacheDirectory = nil
        }
    }

    /// Registers an additional local resource root (e.g. macOS `.app/Contents/Resources` or project `assets/` parent).
    public func registerResourceDirectory(_ url: URL) {
        lock.lock()
        if !searchDirectories.contains(url) {
            searchDirectories.append(url)
        }
        lock.unlock()
    }

    /// Swaps the underlying `URLSession` (used by deterministic offline unit tests).
    public func setURLSessionForTesting(_ session: URLSession) {
        lock.lock()
        self.urlSession = session
        lock.unlock()
    }

    public func clearCaches() {
        memoryCache.removeAllObjects()
        if let dir = diskCacheDirectory {
            diskQueue.sync {
                try? FileManager.default.removeItem(at: dir)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    /// Synchronously returns an already-cached decoded image if present in `NSCache`.
    public func cachedImage(for src: String) -> LakeportDecodedImage? {
        let key = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return memoryCache.object(forKey: key as NSString)?.decoded
    }

    /// Synchronously resolves cached, `data:`, `file://`, local `assets/...`, or disk-cached `http(s)://` images
    /// (used by deterministic headless PNG snapshot rendering when no runloop tick is available).
    public func decodeLocalOrCached(for rawSrc: String) -> LakeportDecodedImage? {
        let src = rawSrc.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !src.isEmpty else { return nil }
        if let hit = memoryCache.object(forKey: src as NSString)?.decoded {
            return hit
        }
        let decoded: LakeportDecodedImage?
        let lower = src.lowercased()
        if lower.hasPrefix("data:") {
            decoded = try? Self.decodeDataUri(src)
        } else if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            if let diskBytes = readDiskCache(for: src) {
                decoded = try? Self.decodeImageData(diskBytes)
            } else {
                decoded = nil
            }
        } else {
            lock.lock()
            let extraDirs = searchDirectories
            lock.unlock()
            if let bytes = try? Self.loadLocalBytes(src: src, searchDirectories: extraDirs) {
                let mime = lower.hasSuffix(".svg") ? "image/svg+xml" : nil
                decoded = try? Self.decodeImageData(bytes, mimeHint: mime)
            } else {
                decoded = nil
            }
        }
        if let img = decoded {
            let cost = max(1, img.pixelWidth * img.pixelHeight * 4 * max(1, img.frames.count))
            memoryCache.setObject(CacheEntry(img), forKey: src as NSString, cost: cost)
        }
        return decoded
    }

    /// Loads and decodes `src` off the main thread, coalescing duplicate in-flight requests and delivering on the main queue.
    @discardableResult
    public func load(
        src rawSrc: String,
        deliverOnMain: Bool = true,
        completion: @escaping @Sendable (Result<LakeportDecodedImage, Error>) -> Void
    ) -> LakeportImageLoadToken {
        let src = rawSrc.trimmingCharacters(in: .whitespacesAndNewlines)
        let deliver: @Sendable (Result<LakeportDecodedImage, Error>) -> Void = { result in
            if deliverOnMain && !Thread.isMainThread {
                DispatchQueue.main.async { completion(result) }
            } else {
                completion(result)
            }
        }

        guard !src.isEmpty else {
            deliver(.failure(PipelineError.emptySource))
            return LakeportImageLoadToken {}
        }

        if let hit = memoryCache.object(forKey: src as NSString)?.decoded {
            deliver(.success(hit))
            return LakeportImageLoadToken {}
        }

        let tokenId = UUID()
        lock.lock()
        if var existing = inFlight[src] {
            existing.callbacks[tokenId] = deliver
            inFlight[src] = existing
            lock.unlock()
            return makeCancellationToken(src: src, tokenId: tokenId)
        }
        var group = CoalescedGroup()
        group.callbacks[tokenId] = deliver
        inFlight[src] = group
        let activeSession = self.urlSession
        let extraDirs = self.searchDirectories
        lock.unlock()

        if src.lowercased().hasPrefix("data:") {
            decodeQueue.async { [weak self] in
                guard let self else { return }
                let result = Result { try Self.decodeDataUri(src) }
                self.completeGroup(src: src, result: result)
            }
        } else if src.lowercased().hasPrefix("http://") || src.lowercased().hasPrefix("https://") {
            decodeQueue.async { [weak self] in
                guard let self else { return }
                if let diskBytes = self.readDiskCache(for: src),
                   let decoded = try? Self.decodeImageData(diskBytes) {
                    self.completeGroup(src: src, result: .success(decoded))
                    return
                }
                guard let url = URL(string: src) else {
                    self.completeGroup(src: src, result: .failure(PipelineError.unsupportedSource(src)))
                    return
                }
                let task = activeSession.dataTask(with: url) { [weak self] data, response, error in
                    guard let self else { return }
                    if let error = error {
                        if (error as NSError).code == NSURLErrorCancelled {
                            return
                        }
                        self.completeGroup(src: src, result: .failure(error))
                        return
                    }
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        self.completeGroup(src: src, result: .failure(PipelineError.unsupportedSource("HTTP \(http.statusCode): \(src)")))
                        return
                    }
                    guard let bytes = data, !bytes.isEmpty else {
                        self.completeGroup(src: src, result: .failure(PipelineError.decodeFailed))
                        return
                    }
                    let mimeHint = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")
                    self.decodeQueue.async { [weak self] in
                        guard let self else { return }
                        do {
                            let decoded = try Self.decodeImageData(bytes, mimeHint: mimeHint)
                            self.writeDiskCache(bytes, for: src)
                            self.completeGroup(src: src, result: .success(decoded))
                        } catch {
                            self.completeGroup(src: src, result: .failure(error))
                        }
                    }
                }
                self.lock.lock()
                if var g = self.inFlight[src] {
                    g.networkTask = task
                    self.inFlight[src] = g
                    self.lock.unlock()
                    task.resume()
                } else {
                    self.lock.unlock()
                    task.cancel()
                }
            }
        } else {
            decodeQueue.async { [weak self] in
                guard let self else { return }
                do {
                    let bytes = try Self.loadLocalBytes(src: src, searchDirectories: extraDirs)
                    let mime = src.lowercased().hasSuffix(".svg") ? "image/svg+xml" : nil
                    let decoded = try Self.decodeImageData(bytes, mimeHint: mime)
                    self.completeGroup(src: src, result: .success(decoded))
                } catch {
                    self.completeGroup(src: src, result: .failure(error))
                }
            }
        }

        return makeCancellationToken(src: src, tokenId: tokenId)
    }

    private func makeCancellationToken(src: String, tokenId: UUID) -> LakeportImageLoadToken {
        LakeportImageLoadToken { [weak self] in
            guard let self else { return }
            var taskToCancel: URLSessionDataTask?
            self.lock.lock()
            if var group = self.inFlight[src] {
                group.callbacks.removeValue(forKey: tokenId)
                if group.callbacks.isEmpty {
                    self.inFlight.removeValue(forKey: src)
                    taskToCancel = group.networkTask
                } else {
                    self.inFlight[src] = group
                }
            }
            self.lock.unlock()
            taskToCancel?.cancel()
        }
    }

    private func completeGroup(src: String, result: Result<LakeportDecodedImage, Error>) {
        if case .success(let decoded) = result {
            let cost = max(1, decoded.pixelWidth * decoded.pixelHeight * 4 * max(1, decoded.frames.count))
            memoryCache.setObject(CacheEntry(decoded), forKey: src as NSString, cost: cost)
        }

        let callbacks: [@Sendable (Result<LakeportDecodedImage, Error>) -> Void]
        lock.lock()
        if let group = inFlight.removeValue(forKey: src) {
            callbacks = Array(group.callbacks.values)
        } else {
            callbacks = []
        }
        lock.unlock()

        for cb in callbacks {
            cb(result)
        }
    }

    // MARK: - Disk Cache

    private func diskFileURL(for src: String) -> URL? {
        guard let dir = diskCacheDirectory else { return nil }
        let digest = SHA256.hash(data: Data(src.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(hex + ".imgcache", isDirectory: false)
    }

    private func readDiskCache(for src: String) -> Data? {
        guard let fileURL = diskFileURL(for: src) else { return nil }
        return diskQueue.sync {
            try? Data(contentsOf: fileURL)
        }
    }

    private func writeDiskCache(_ data: Data, for src: String) {
        guard let fileURL = diskFileURL(for: src) else { return }
        diskQueue.async {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - URI & Local File Resolution

    private static func decodeDataUri(_ uri: String) throws -> LakeportDecodedImage {
        guard let commaIdx = uri.firstIndex(of: ",") else {
            throw PipelineError.invalidDataUri
        }
        let meta = String(uri[uri.index(uri.startIndex, offsetBy: 5)..<commaIdx])
        let payload = String(uri[uri.index(after: commaIdx)...])
        let lowerMeta = meta.lowercased()
        let isBase64 = lowerMeta.contains(";base64")
        let mimeType = lowerMeta.split(separator: ";").first.map(String.init) ?? "application/octet-stream"

        let rawBytes: Data
        if isBase64 {
            guard let decoded = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else {
                throw PipelineError.invalidDataUri
            }
            rawBytes = decoded
        } else {
            let unescaped = payload.removingPercentEncoding ?? payload
            rawBytes = Data(unescaped.utf8)
        }
        return try decodeImageData(rawBytes, mimeHint: mimeType)
    }

    private static func loadLocalBytes(src: String, searchDirectories: [URL]) throws -> Data {
        if src.lowercased().hasPrefix("file://"), let url = URL(string: src) {
            return try Data(contentsOf: url)
        }

        let normalized = src.hasPrefix("./") ? String(src.dropFirst(2)) : (src.hasPrefix("/") ? src : src)
        if src.hasPrefix("/"), FileManager.default.fileExists(atPath: src) {
            return try Data(contentsOf: URL(fileURLWithPath: src))
        }

        let relativeTrimmed = normalized.hasPrefix("/") ? String(normalized.dropFirst()) : normalized
        var candidateURLs: [URL] = []

        for dir in searchDirectories {
            candidateURLs.append(dir.appendingPathComponent(relativeTrimmed))
        }
        if let resURL = Bundle.main.resourceURL {
            candidateURLs.append(resURL.appendingPathComponent(relativeTrimmed))
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        candidateURLs.append(cwdURL.appendingPathComponent(relativeTrimmed))

        for candidate in candidateURLs {
            if FileManager.default.fileExists(atPath: candidate.path),
               let bytes = try? Data(contentsOf: candidate) {
                return bytes
            }
        }

        throw PipelineError.assetNotFound(src)
    }

    // MARK: - ImageIO Decoding + EXIF 1..8 Normalization + Multi-Frame Animation Extraction

    public static func decodeImageData(_ data: Data, mimeHint: String? = nil) throws -> LakeportDecodedImage {
        guard !data.isEmpty else {
            throw PipelineError.decodeFailed
        }

        let isSvg = (mimeHint?.lowercased().contains("svg") == true) || looksLikeSvgXml(data)
        if isSvg, let svgImg = rasterizeInlineSvgData(data) {
            return LakeportDecodedImage(frames: [svgImg], frameDelays: [0])
        }

        if let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: true] as CFDictionary) {
            let count = CGImageSourceGetCount(src)
            if count == 1 {
                if let rawCg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) {
                    let orientation = readExifOrientation(source: src, index: 0)
                    let upright = normalizeExifOrientation(rawCg, orientation: orientation)
                    return LakeportDecodedImage(frames: [upright], frameDelays: [0])
                }
            } else if count > 1 {
                var frames: [CGImage] = []
                var delays: [Double] = []
                frames.reserveCapacity(count)
                delays.reserveCapacity(count)

                let containerOrientation = readContainerOrientation(source: src)
                for idx in 0..<count {
                    guard let rawCg = CGImageSourceCreateImageAtIndex(src, idx, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                        continue
                    }
                    let frameOrientation = readExifOrientation(source: src, index: idx, fallback: containerOrientation)
                    let upright = normalizeExifOrientation(rawCg, orientation: frameOrientation)
                    let delay = readFrameDelay(source: src, index: idx)
                    frames.append(upright)
                    delays.append(delay)
                }

                if frames.count == 1 {
                    return LakeportDecodedImage(frames: frames, frameDelays: [0])
                } else if frames.count > 1 {
                    return LakeportDecodedImage(frames: frames, frameDelays: delays)
                }
            }
        }

        // Platform fallback (e.g. SVG or platform-specific raster codecs on UIKit / AppKit)
        #if canImport(UIKit)
        if let uiImg = UIImage(data: data), let cg = uiImg.cgImage {
            let ex = exifOrientation(from: uiImg.imageOrientation)
            return LakeportDecodedImage(frames: [normalizeExifOrientation(cg, orientation: ex)], frameDelays: [0])
        }
        #elseif canImport(AppKit)
        if let nsImg = NSImage(data: data) {
            var proposed = CGRect(origin: .zero, size: nsImg.size)
            if proposed.width <= 0 || proposed.height <= 0 {
                proposed = CGRect(x: 0, y: 0, width: 128, height: 128)
            }
            if let cg = nsImg.cgImage(forProposedRect: &proposed, context: nil, hints: nil) {
                return LakeportDecodedImage(frames: [cg], frameDelays: [0])
            }
        }
        #endif

        throw PipelineError.decodeFailed
    }

    private static func readContainerOrientation(source: CGImageSource) -> Int {
        guard let props = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] else {
            return 1
        }
        if let n = props[kCGImagePropertyOrientation] as? NSNumber {
            return n.intValue
        }
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let n = tiff[kCGImagePropertyTIFFOrientation] as? NSNumber {
            return n.intValue
        }
        return 1
    }

    private static func readExifOrientation(source: CGImageSource, index: Int, fallback: Int = 1) -> Int {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return fallback
        }
        if let n = props[kCGImagePropertyOrientation] as? NSNumber {
            return n.intValue
        }
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let n = tiff[kCGImagePropertyTIFFOrientation] as? NSNumber {
            return n.intValue
        }
        return fallback
    }

    /// Reads per-frame delay for GIF, Animated WebP, or APNG, clamping `< 0.011s` to `0.1s` per browser/WebKit spec.
    public static func readFrameDelay(source: CGImageSource, index: Int) -> Double {
        var rawDelay: Double?
        if let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] {
            if let gif = props[kCGImagePropertyGIFDictionary as String] as? [String: Any] {
                if let u = gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? NSNumber, u.doubleValue > 0 {
                    rawDelay = u.doubleValue
                } else if let d = gif[kCGImagePropertyGIFDelayTime as String] as? NSNumber {
                    rawDelay = d.doubleValue
                }
            }
            if rawDelay == nil, let webp = props["{WebP}"] as? [String: Any] {
                if let u = webp["UnclampedDelayTime"] as? NSNumber, u.doubleValue > 0 {
                    rawDelay = u.doubleValue
                } else if let d = webp["DelayTime"] as? NSNumber {
                    rawDelay = d.doubleValue
                }
            }
            if rawDelay == nil, let png = props[kCGImagePropertyPNGDictionary as String] as? [String: Any] {
                if let u = png["UnclampedDelayTime"] as? NSNumber, u.doubleValue > 0 {
                    rawDelay = u.doubleValue
                } else if let d = png["DelayTime"] as? NSNumber {
                    rawDelay = d.doubleValue
                }
            }
        }
        let d = rawDelay ?? 0.1
        return d < 0.011 ? 0.1 : d
    }

    /// Normalizes EXIF orientations `1..8` into an upright `CGImage` (`orientation == 1`) at full pixel resolution.
    public static func normalizeExifOrientation(_ image: CGImage, orientation: Int) -> CGImage {
        guard (2...8).contains(orientation) else {
            return image
        }
        let rawW = image.width
        let rawH = image.height
        guard rawW > 0, rawH > 0 else { return image }

        let swapAxes = orientation >= 5 && orientation <= 8
        let outW = swapAxes ? rawH : rawW
        let outH = swapAxes ? rawW : rawH

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return image
        }

        let w = CGFloat(outW)
        let h = CGFloat(outH)

        switch orientation {
        case 2: // Mirror horizontal
            ctx.translateBy(x: w, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        case 3: // Rotate 180°
            ctx.translateBy(x: w, y: h)
            ctx.rotate(by: .pi)
        case 4: // Mirror vertical
            ctx.translateBy(x: 0, y: h)
            ctx.scaleBy(x: 1, y: -1)
        case 5: // Transpose (mirror horizontal + 90° CW)
            ctx.translateBy(x: w, y: h)
            ctx.rotate(by: -.pi / 2)
            ctx.scaleBy(x: 1, y: -1)
        case 6: // Rotate 90° CW
            ctx.translateBy(x: 0, y: h)
            ctx.rotate(by: -.pi / 2)
        case 7: // Transverse (mirror horizontal + 90° CCW)
            ctx.rotate(by: .pi / 2)
            ctx.scaleBy(x: 1, y: -1)
        case 8: // Rotate 90° CCW
            ctx.translateBy(x: w, y: 0)
            ctx.rotate(by: .pi / 2)
        default:
            break
        }

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(rawW), height: CGFloat(rawH)))
        return ctx.makeImage() ?? image
    }

    #if canImport(UIKit)
    private static func exifOrientation(from o: UIImage.Orientation) -> Int {
        switch o {
        case .up: return 1
        case .upMirrored: return 2
        case .down: return 3
        case .downMirrored: return 4
        case .leftMirrored: return 5
        case .right: return 6
        case .rightMirrored: return 7
        case .left: return 8
        @unknown default: return 1
        }
    }
    #endif

    // MARK: - Inline data:image/svg+xml XML Mini-Rasterizer via SvgScene + CoreGraphics

    private static func looksLikeSvgXml(_ data: Data) -> Bool {
        let prefix = String(decoding: data.prefix(256), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return prefix.hasPrefix("<svg") || (prefix.hasPrefix("<?xml") && prefix.contains("<svg"))
    }

    private final class SvgXmlCollector: NSObject, XMLParserDelegate {
        final class Node {
            let tag: String
            let attrs: [String: String]
            var children: [Node] = []
            init(tag: String, attrs: [String: String]) {
                self.tag = tag
                self.attrs = attrs
            }
        }

        var root: Node?
        private var stack: [Node] = []

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            let node = Node(tag: local, attrs: attributeDict)
            if let parent = stack.last {
                parent.children.append(node)
            } else if local.lowercased() == "svg" {
                root = node
            }
            stack.append(node)
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if !stack.isEmpty {
                stack.removeLast()
            }
        }
    }

    private static func mapSvgXmlAttrs(_ tag: String, _ raw: [String: String], isRoot: Bool) -> [String: String] {
        var out: [String: String] = [:]
        if isRoot {
            let vb: String
            if let v = raw["viewBox"] ?? raw["viewbox"], !v.isEmpty {
                vb = v
            } else {
                let w = raw["width"]?.replacingOccurrences(of: "px", with: "") ?? "24"
                let h = raw["height"]?.replacingOccurrences(of: "px", with: "") ?? "24"
                vb = "0 0 \(w) \(h)"
            }
            out["lp-svg"] = vb
            if let f = raw["fill"] { out["lp-svg-fill"] = f }
            if let s = raw["stroke"] { out["lp-svg-stroke"] = s }
            if let sw = raw["stroke-width"] { out["lp-svg-stroke-width"] = sw }
            if let lc = raw["stroke-linecap"] { out["lp-svg-stroke-linecap"] = lc }
            if let lj = raw["stroke-linejoin"] { out["lp-svg-stroke-linejoin"] = lj }
            if let op = raw["opacity"] { out["lp-opacity"] = op }
            return out
        }

        out["lp-svg-shape"] = tag
        let directMap: [(String, String)] = [
            ("id", "lp-id"),
            ("d", "lp-d"),
            ("cx", "lp-cx"), ("cy", "lp-cy"), ("r", "lp-r"),
            ("rx", "lp-rx"), ("ry", "lp-ry"),
            ("x", "lp-x"), ("y", "lp-y"),
            ("width", "lp-w"), ("height", "lp-h"),
            ("x1", "lp-x1"), ("y1", "lp-y1"), ("x2", "lp-x2"), ("y2", "lp-y2"),
            ("fx", "lp-fx"), ("fy", "lp-fy"),
            ("points", "lp-points"),
            ("fill", "lp-fill"),
            ("stroke", "lp-stroke"),
            ("stroke-width", "lp-stroke-width"),
            ("stroke-linecap", "lp-stroke-linecap"),
            ("stroke-linejoin", "lp-stroke-linejoin"),
            ("opacity", "lp-opacity"),
            ("fill-opacity", "lp-fill-opacity"),
            ("stroke-opacity", "lp-stroke-opacity"),
            ("fill-rule", "lp-fill-rule"),
            ("clip-rule", "lp-clip-rule"),
            ("clip-path", "lp-clip-path"),
            ("transform", "lp-transform"),
            ("offset", "lp-offset"),
            ("stop-color", "lp-stop-color"),
            ("stop-opacity", "lp-stop-opacity"),
            ("gradientUnits", "lp-gradient-units"),
            ("gradientTransform", "lp-transform"),
            ("clipPathUnits", "lp-clip-units")
        ]
        for (xmlKey, lpKey) in directMap {
            if let v = raw[xmlKey] {
                out[lpKey] = v
            }
        }
        return out
    }

    private static func toSvgTreeNode(_ node: SvgXmlCollector.Node) -> SvgTreeElement {
        let mapped = mapSvgXmlAttrs(node.tag, node.attrs, isRoot: false)
        let kids = node.children.map { toSvgTreeNode($0) }
        return SvgTreeElement(
            color: 0xFF000000,
            attr: { mapped[$0] },
            children: kids
        )
    }

    private static func rasterizeInlineSvgData(_ data: Data) -> CGImage? {
        let parser = XMLParser(data: data)
        let collector = SvgXmlCollector()
        parser.delegate = collector
        guard parser.parse(), let root = collector.root else {
            return nil
        }
        let rootAttrs = mapSvgXmlAttrs("svg", root.attrs, isRoot: true)
        guard let vb = SvgViewBox.parse(rootAttrs["lp-svg"] ?? "0 0 24 24") else {
            return nil
        }
        let wPx = max(1, Int((Float(root.attrs["width"]?.replacingOccurrences(of: "px", with: "") ?? "") ?? vb.width).rounded(.up)))
        let hPx = max(1, Int((Float(root.attrs["height"]?.replacingOccurrences(of: "px", with: "") ?? "") ?? vb.height).rounded(.up)))
        let scene = SvgScene.buildTree(
            viewBox: vb,
            containerColor: 0xFF000000,
            attr: { rootAttrs[$0] },
            children: root.children.map { toSvgTreeNode($0) }
        )
        return scene.rasterizeToCGImage(
            size: CGSize(width: CGFloat(wPx), height: CGFloat(hPx)),
            scale: 2.0
        )
    }
}
