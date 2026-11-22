import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Apple FoundationModels bridge. Framework presence alone never establishes model readiness.
/// No NLP heuristics or remote inference fallback are used.
public final class OnDeviceAiPlugin: LakeportNativePlugin {
    public let pluginId: String = "dev.lakeport.on-device-ai"
    public static let badgeViewType: String = "dev.lakeport.on-device-ai.badge"

    public init() {}

    public static func register() {
        let plugin = OnDeviceAiPlugin()
        LakeportPluginRegistry.shared.register(plugin: plugin)
        LakeportPluginRegistry.shared.registerView(
            type: badgeViewType,
            create: { propsJson in Self.makeBadgeView(propsJson: propsJson) },
            update: { view, propsJson in Self.updateBadgeView(view, propsJson: propsJson) }
        )
    }

    // MARK: - WirePack Helpers

    private static func escSeg(_ s: String) -> String {
        var out = String()
        out.reserveCapacity(s.count + 4)
        for ch in s {
            if ch == "\\" {
                out.append("\\\\")
            } else if ch == "|" {
                out.append("\\p")
            } else {
                out.append(ch)
            }
        }
        out.append("|")
        return out
    }

    private static func unescSeg(_ s: String) -> (String, String) {
        var first = String()
        var idx = s.startIndex
        while idx < s.endIndex {
            let c = s[idx]
            let next = s.index(after: idx)
            if c == "\\" && next < s.endIndex {
                let c2 = s[next]
                if c2 == "\\" {
                    first.append("\\")
                    idx = s.index(after: next)
                    continue
                } else if c2 == "p" {
                    first.append("|")
                    idx = s.index(after: next)
                    continue
                }
            }
            if c == "|" {
                return (first, String(s[next...]))
            }
            first.append(c)
            idx = next
        }
        return (first, "")
    }

    private static func packPair(_ a: String, _ b: String) -> String {
        escSeg(a) + b
    }

    private static func unavailableReason() -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(let reason): return "Apple FoundationModels unavailable: \(reason)"
            @unknown default: return "Unknown Apple FoundationModels availability"
            }
        }
        #endif
        return "Apple FoundationModels requires a supported SDK and macOS 26 / iOS 26 or later"
    }

    public func invoke(
        method: String,
        payload: String,
        completion: @escaping (Result<String, LakeportPluginError>) -> Void
    ) {
        if method == "availability" {
            let reason = Self.unavailableReason()
            completion(.success(Self.packPair(reason == nil ? "1" : "0",
                Self.packPair(reason == nil ? "apple-intelligence" : "unavailable",
                    Self.packPair(reason == nil ? "1" : "0", reason ?? "Apple FoundationModels system model")))))
            return
        }
        guard method == "summarize" || method == "rewrite" else {
            completion(.failure(LakeportPluginError(code: .notImplemented, message: "Unknown method '\(method)'")))
            return
        }
        let (arg, text) = Self.unescSeg(payload)
        let prompt: String
        if method == "summarize" {
            guard payload.contains("|"), let count = Int(arg), (1...8).contains(count) else {
                completion(.failure(LakeportPluginError(code: .invalidArgs, message: "maxSentences must be 1...8")))
                return
            }
            prompt = "Summarize the following text in at most \(arg) sentences. Return only the summary:\n\n\(text)"
        } else {
            guard payload.contains("|"), ["concise", "friendly", "professional", "proofread"].contains(arg) else {
                completion(.failure(LakeportPluginError(code: .invalidArgs, message: "Invalid rewrite tone")))
                return
            }
            prompt = "Rewrite the following text with this instruction: \(arg). Return only the rewritten text:\n\n\(text)"
        }
        if let reason = Self.unavailableReason() {
            completion(.failure(LakeportPluginError(code: .unavailable, message: reason)))
            return
        }
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) {
            Task { @MainActor in
                do {
                    let session = LanguageModelSession(model: .default)
                    let response = try await session.respond(to: prompt)
                    completion(.success(Self.packPair("apple-intelligence", response.content)))
                } catch {
                    completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
                }
            }
            return
        }
        #endif
        completion(.failure(LakeportPluginError(code: .unavailable, message: "Apple FoundationModels unavailable")))
    }

    public func subscribe(
        event: String,
        payload: String,
        emit: @escaping (String) -> Void,
        fail: @escaping (LakeportPluginError) -> Void
    ) -> (() -> Void)? {
        guard event == "streamPrompt" else {
            fail(LakeportPluginError(code: .notImplemented, message: "Unknown stream '\(event)'"))
            return nil
        }
        if let reason = Self.unavailableReason() {
            fail(LakeportPluginError(code: .unavailable, message: reason))
            return nil
        }
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) {
            let task = Task { @MainActor in
                do {
                    let session = LanguageModelSession(model: .default)
                    var previous = ""
                    for try await snapshot in session.streamResponse(to: payload) {
                        try Task.checkCancellation()
                        // FoundationModels streams cumulative snapshots; the wire carries deltas.
                        guard snapshot.content.hasPrefix(previous) else {
                            throw LakeportPluginError(code: .runtimeError, message: "Model revised an already emitted prefix")
                        }
                        let delta = String(snapshot.content.dropFirst(previous.count))
                        if !delta.isEmpty { emit(Self.packPair("0", delta)) }
                        previous = snapshot.content
                    }
                    try Task.checkCancellation()
                    emit(Self.packPair("1", ""))
                } catch is CancellationError {
                    // Host owns unsubscribe settlement; never emit after cancellation.
                } catch {
                    if !Task.isCancelled {
                        fail(LakeportPluginError(code: .runtimeError, message: String(describing: error)))
                    }
                }
            }
            return { task.cancel() }
        }
        #endif
        fail(LakeportPluginError(code: .unavailable, message: "Apple FoundationModels unavailable"))
        return nil
    }

    // MARK: - Wrapped Native Platform Badge View (UIView / NSView)

    private static func parseBadgeProps(_ propsJson: String) -> (label: String, status: String) {
        if let data = propsJson.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let lbl = (obj["label"] as? String) ?? "Apple Intelligence"
            let st = (obj["status"] as? String) ?? "unverified"
            return (lbl, st)
        }
        return ("Apple Intelligence", "unverified")
    }

    #if canImport(UIKit)
    private static func makeBadgeView(propsJson: String) -> UIView {
        let container = UIView()
        container.layer.cornerRadius = 11
        container.layer.borderWidth = 1
        container.layer.borderColor = UIColor.systemIndigo.withAlphaComponent(0.45).cgColor
        container.backgroundColor = UIColor.systemIndigo.withAlphaComponent(0.12)
        let label = UILabel()
        label.tag = 7101
        label.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        label.textColor = UIColor.systemIndigo
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        updateBadgeView(container, propsJson: propsJson)
        return container
    }

    private static func updateBadgeView(_ view: UIView, propsJson: String) {
        let p = parseBadgeProps(propsJson)
        if let label = view.viewWithTag(7101) as? UILabel {
            label.text = "✦ \(p.label) · \(p.status)"
        }
    }
    #elseif canImport(AppKit)
    private static func makeBadgeView(propsJson: String) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 11
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.systemIndigo.withAlphaComponent(0.45).cgColor
        container.layer?.backgroundColor = NSColor.systemIndigo.withAlphaComponent(0.12).cgColor
        let tf = NSTextField(labelWithString: "")
        tf.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        tf.textColor = NSColor.systemIndigo
        tf.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(tf)
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            tf.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            tf.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        updateBadgeView(container, propsJson: propsJson)
        return container
    }

    private static func updateBadgeView(_ view: NSView, propsJson: String) {
        let p = parseBadgeProps(propsJson)
        if let tf = view.subviews.compactMap({ $0 as? NSTextField }).first {
            tf.stringValue = "✦ \(p.label) · \(p.status)"
        }
    }
    #endif
}
